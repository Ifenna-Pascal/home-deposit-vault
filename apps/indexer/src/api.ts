import cors from 'cors';
import express, { type NextFunction, type Request, type Response } from 'express';
import { getAddress, isAddress } from 'viem';
import { PLAN_STATES, expectedBy, planStatus, type ScheduleProgram } from '@hdv/shared';
import { config } from './config';
import type { Database, PlanDoc, ProgramDoc } from './db';

export interface IndexerState {
  head: bigint;
  cursor: bigint;
  lastError: string | null;
  lastTickAt: number | null;
}

const idRe = /^\d+$/;
const nowSec = () => BigInt(Math.floor(Date.now() / 1000));

function schedule(p: ProgramDoc): ScheduleProgram {
  return {
    startTime: BigInt(p.startTime),
    installmentInterval: BigInt(p.installmentInterval),
    installmentCount: BigInt(p.installmentCount),
    graceSeconds: BigInt(p.graceSeconds),
  };
}

/** Mongo doc -> API shape: _id becomes id. */
function out<T extends { _id: string }>(doc: T): Omit<T, '_id'> & { id: string } {
  const { _id, ...rest } = doc;
  return { id: _id, ...rest };
}

function enrichPlan(plan: PlanDoc, program: ProgramDoc | undefined) {
  const state = PLAN_STATES[plan.state] ?? 'Active';
  let status: string = state;
  let expectedNow = '0';
  if (program) {
    const sp = schedule(program);
    status = planStatus({ state: PLAN_STATES[plan.state] ?? 'Active', deposited: BigInt(plan.deposited), target: BigInt(plan.target) }, sp, nowSec());
    expectedNow = expectedBy(BigInt(plan.target), sp, nowSec()).toString();
  }
  return { ...out(plan), state, status, expectedNow };
}

function programPhase(p: ProgramDoc): 'enrolling' | 'saving' | 'matured' {
  const now = Math.floor(Date.now() / 1000);
  if (now >= p.maturityTime) return 'matured';
  if (now > p.enrollmentEnd) return 'saving';
  return 'enrolling';
}

const wrap =
  (fn: (req: Request, res: Response) => Promise<unknown>) =>
  (req: Request, res: Response, next: NextFunction) =>
    fn(req, res).catch(next);

function limitOf(req: Request, def = 50, max = 200): number {
  const n = Number(req.query.limit ?? def);
  return Number.isFinite(n) ? Math.min(Math.max(Math.trunc(n), 1), max) : def;
}
function skipOf(req: Request): number {
  const n = Number(req.query.skip ?? 0);
  return Number.isFinite(n) ? Math.max(Math.trunc(n), 0) : 0;
}

export function createApi(db: Database, state: IndexerState) {
  const { c } = db;
  const app = express();
  app.use(cors({ origin: config.corsOrigins }));
  app.disable('x-powered-by');

  const bad = (res: Response, msg: string) => res.status(400).json({ error: msg });
  const notFound = (res: Response, what: string) => res.status(404).json({ error: `${what} not found` });

  app.get('/health', (_req, res) => {
    const lag = state.head > state.cursor ? Number(state.head - state.cursor) : 0;
    res.json({
      ok: state.lastError === null,
      network: config.network,
      chainId: config.chainId,
      cursor: Number(state.cursor),
      head: Number(state.head),
      lagBlocks: lag,
      lastTickAt: state.lastTickAt,
      lastError: state.lastError,
    });
  });

  app.get('/config', (_req, res) => {
    res.json({ network: config.network, chainId: config.chainId, contracts: config.deployment.contracts });
  });

  /* ------------------------------- programs ------------------------------- */

  app.get(
    '/programs',
    wrap(async (_req, res) => {
      const programs = await c.programs.find().sort({ _id: 1 }).toArray();
      const stats = await c.plans
        .aggregate<{ _id: string; planCount: number; totalDeposited: { toString(): string } }>([
          { $group: { _id: '$programId', planCount: { $sum: 1 }, totalDeposited: { $sum: { $toDecimal: '$deposited' } } } },
        ])
        .toArray();
      const byId = new Map(stats.map((x) => [x._id, x]));
      res.json(
        programs
          .sort((a, b) => Number(b._id) - Number(a._id))
          .map((p) => ({
            ...out(p),
            phase: programPhase(p),
            planCount: byId.get(p._id)?.planCount ?? 0,
            totalDeposited: byId.get(p._id)?.totalDeposited.toString() ?? '0',
          })),
      );
    }),
  );

  app.get(
    '/programs/:id',
    wrap(async (req, res) => {
      if (!idRe.test(req.params.id)) return bad(res, 'invalid id');
      const p = await c.programs.findOne({ _id: req.params.id });
      if (!p) return notFound(res, 'program');
      const planCount = await c.plans.countDocuments({ programId: p._id });
      res.json({ ...out(p), phase: programPhase(p), planCount });
    }),
  );

  /* --------------------------------- plans -------------------------------- */

  async function plansResponse(filter: Record<string, string>, req: Request) {
    const plans = await c.plans.find(filter).sort({ _id: -1 }).skip(skipOf(req)).limit(limitOf(req)).toArray();
    const programs = await c.programs.find({ _id: { $in: [...new Set(plans.map((p) => p.programId))] } }).toArray();
    const byId = new Map(programs.map((p) => [p._id, p]));
    return plans.map((p) => ({ ...enrichPlan(p, byId.get(p.programId)), program: byId.get(p.programId) ? out(byId.get(p.programId)!) : null }));
  }

  app.get(
    '/plans',
    wrap(async (req, res) => {
      const filter: Record<string, string> = {};
      if (req.query.owner) {
        if (!isAddress(String(req.query.owner))) return bad(res, 'invalid owner');
        filter.owner = String(req.query.owner).toLowerCase();
      }
      if (req.query.programId) {
        if (!idRe.test(String(req.query.programId))) return bad(res, 'invalid programId');
        filter.programId = String(req.query.programId);
      }
      if (req.query.groupId) {
        if (!idRe.test(String(req.query.groupId))) return bad(res, 'invalid groupId');
        filter.groupId = String(req.query.groupId);
      }
      res.json(await plansResponse(filter, req));
    }),
  );

  app.get(
    '/plans/:id',
    wrap(async (req, res) => {
      if (!idRe.test(req.params.id)) return bad(res, 'invalid id');
      const plan = await c.plans.findOne({ _id: req.params.id });
      if (!plan) return notFound(res, 'plan');
      const program = await c.programs.findOne({ _id: plan.programId });
      const history = await c.events.find({ 'args.planId': plan._id }).sort({ blockNumber: -1, logIndex: -1 }).limit(100).toArray();
      res.json({ ...enrichPlan(plan, program ?? undefined), program: program ? out(program) : null, history: history.map(out) });
    }),
  );

  /* --------------------------------- users -------------------------------- */

  function wallet(req: Request, res: Response): string | null {
    const a = req.params.address;
    if (!isAddress(a)) {
      bad(res, 'invalid address');
      return null;
    }
    return a;
  }

  app.get(
    '/users/:address/plans',
    wrap(async (req, res) => {
      const a = wallet(req, res);
      if (!a) return;
      res.json(await plansResponse({ owner: a.toLowerCase() }, req));
    }),
  );

  app.get(
    '/users/:address/groups',
    wrap(async (req, res) => {
      const a = wallet(req, res);
      if (!a) return;
      const lower = a.toLowerCase();
      const groups = await c.groups.find({ $or: [{ members: lower }, { invited: lower }] }).sort({ _id: -1 }).toArray();
      res.json(
        groups.map((g) => ({
          ...out(g),
          members: g.members ?? [],
          invited: g.invited ?? [],
          isMember: (g.members ?? []).includes(lower),
          isInvited: (g.invited ?? []).includes(lower),
        })),
      );
    }),
  );

  app.get(
    '/users/:address/holdings',
    wrap(async (req, res) => {
      const a = wallet(req, res);
      if (!a) return;
      const holdings = await c.holdings.find({ holder: a.toLowerCase(), balance: { $ne: '0' } }).toArray();
      const props = await c.properties.find({ _id: { $in: holdings.map((h) => h.tokenId) } }).toArray();
      const byId = new Map(props.map((p) => [p._id, p]));
      res.json(holdings.map((h) => ({ ...out(h), property: byId.get(h.tokenId) ? out(byId.get(h.tokenId)!) : null })));
    }),
  );

  app.get(
    '/users/:address/activity',
    wrap(async (req, res) => {
      const a = wallet(req, res);
      if (!a) return;
      const addr = getAddress(a);
      const events = await c.events
        .find({ $or: [{ 'args.saver': addr }, { 'args.beneficiary': addr }, { 'args.holder': addr }, { 'args.user': addr }] })
        .sort({ blockNumber: -1, logIndex: -1 })
        .skip(skipOf(req))
        .limit(limitOf(req))
        .toArray();
      res.json(events.map(out));
    }),
  );

  app.get(
    '/compliance/:address',
    wrap(async (req, res) => {
      const a = wallet(req, res);
      if (!a) return;
      const doc = await c.compliance.findOne({ _id: a.toLowerCase() });
      const approvedUntil = doc?.approvedUntil ?? 0;
      const frozen = doc?.frozen ?? false;
      res.json({ address: getAddress(a), approvedUntil, frozen, approved: approvedUntil > Date.now() / 1000 && !frozen });
    }),
  );

  /* -------------------------------- groups -------------------------------- */

  app.get(
    '/groups/:id',
    wrap(async (req, res) => {
      if (!idRe.test(req.params.id)) return bad(res, 'invalid id');
      const g = await c.groups.findOne({ _id: req.params.id });
      if (!g || g.name === undefined) return notFound(res, 'group');
      const plans = await c.plans.find({ _id: { $in: g.planIds ?? [] } }).toArray();
      const programs = await c.programs.find({ _id: { $in: [...new Set(plans.map((p) => p.programId))] } }).toArray();
      const byId = new Map(programs.map((p) => [p._id, p]));
      const enriched = plans.map((p) => enrichPlan(p, byId.get(p.programId)));
      const totalTarget = plans.reduce((s, p) => s + BigInt(p.target), 0n);
      const totalDeposited = plans.reduce((s, p) => s + BigInt(p.deposited), 0n);
      res.json({
        ...out(g),
        members: g.members ?? [],
        invited: g.invited ?? [],
        plans: enriched,
        totalTarget: totalTarget.toString(),
        totalDeposited: totalDeposited.toString(),
      });
    }),
  );

  /* ------------------------------- properties ------------------------------ */

  app.get(
    '/properties',
    wrap(async (_req, res) => {
      const props = await c.properties.find().sort({ _id: -1 }).toArray();
      res.json(props.map(out));
    }),
  );

  app.get(
    '/properties/:id',
    wrap(async (req, res) => {
      if (!idRe.test(req.params.id)) return bad(res, 'invalid id');
      const p = await c.properties.findOne({ _id: req.params.id });
      if (!p) return notFound(res, 'property');
      const rent = p.sharesAddress
        ? await c.events.find({ event: 'RentDeposited', address: getAddress(p.sharesAddress) }).sort({ blockNumber: -1 }).limit(100).toArray()
        : [];
      const purchases = await c.events.find({ event: 'Purchased', 'args.propertyId': p._id }).sort({ blockNumber: -1 }).limit(100).toArray();
      const holders = await c.holdings.find({ tokenId: p._id, balance: { $ne: '0' } }).toArray();
      res.json({ ...out(p), rentHistory: rent.map(out), purchases: purchases.map(out), holders: holders.map(out) });
    }),
  );

  /* -------------------------------- activity ------------------------------- */

  app.get(
    '/activity',
    wrap(async (req, res) => {
      const filter: Record<string, string> = {};
      if (req.query.contract) filter.contract = String(req.query.contract);
      if (req.query.event) filter.event = String(req.query.event);
      const events = await c.events.find(filter).sort({ blockNumber: -1, logIndex: -1 }).skip(skipOf(req)).limit(limitOf(req)).toArray();
      res.json(events.map(out));
    }),
  );

  app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
    console.error('API error:', err);
    res.status(500).json({ error: 'internal error' });
  });

  return app;
}
