import {
  decodeEventLog,
  getAddress,
  zeroAddress,
  type Abi,
  type Address,
  type Log,
} from 'viem';
import {
  complianceRegistryAbi,
  propertyFactoryAbi,
  propertyNftAbi,
  propertySharesAbi,
  savingsVaultAbi,
  shareSaleAbi,
} from '@hdv/abis';
import { chain, client } from './chain';
import { config } from './config';
import type { Database, EventDoc, PropertyDoc } from './db';

const log = (...a: unknown[]) => console.log(new Date().toISOString(), ...a);

type Named = { name: string; abi: Abi };

/** Fixed contracts. Share tokens (one per property) are added dynamically. */
const fixed = new Map<string, Named>([
  [config.addr.vault.toLowerCase(), { name: 'SavingsVault', abi: savingsVaultAbi as Abi }],
  [config.addr.sale.toLowerCase(), { name: 'ShareSale', abi: shareSaleAbi as Abi }],
  [config.addr.factory.toLowerCase(), { name: 'PropertyFactory', abi: propertyFactoryAbi as Abi }],
  [config.addr.nft.toLowerCase(), { name: 'PropertyNFT', abi: propertyNftAbi as Abi }],
  [config.addr.registry.toLowerCase(), { name: 'ComplianceRegistry', abi: complianceRegistryAbi as Abi }],
]);

/** bigint -> string so Mongo and JSON never lose precision. */
function plain(value: unknown): unknown {
  if (typeof value === 'bigint') return value.toString();
  if (Array.isArray(value)) return value.map(plain);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, plain(v)]));
  }
  return value;
}

const lower = (a: string) => a.toLowerCase();
const s = (v: unknown) => String(v);

interface Touched {
  programs: Set<string>;
  plans: Set<string>;
  groups: Set<string>;
  properties: Set<string>;
  compliance: Set<string>;
  /** share token address (lowercase) -> holders whose balance changed */
  holders: Map<string, Set<string>>;
  /** share token address (lowercase) discovered in this pass */
  newShares: Set<string>;
}

const newTouched = (): Touched => ({
  programs: new Set(),
  plans: new Set(),
  groups: new Set(),
  properties: new Set(),
  compliance: new Set(),
  holders: new Map(),
  newShares: new Set(),
});

export class Indexer {
  private shares = new Map<string, { tokenId: string }>(); // lowercase share address -> property
  private blockTimes = new Map<bigint, number>();

  constructor(private readonly db: Database) {}

  /** Load known share tokens, so a restart keeps watching them. */
  async init(): Promise<void> {
    const props = await this.db.c.properties.find({ sharesAddress: { $ne: null } }).toArray();
    for (const p of props) if (p.sharesAddress) this.shares.set(lower(p.sharesAddress), { tokenId: p._id });
    log(`watching ${fixed.size} fixed contracts and ${this.shares.size} share tokens`);
  }

  async getCursor(): Promise<bigint> {
    const doc = await this.db.c.meta.findOne({ _id: 'cursor' });
    if (doc) return BigInt(doc.value);
    return BigInt(Math.max(0, config.deployment.startBlock - 1));
  }

  async setCursor(block: bigint): Promise<void> {
    await this.db.c.meta.updateOne({ _id: 'cursor' }, { $set: { value: Number(block) } }, { upsert: true });
  }

  /** Index every log in [from, to]. Safe to run again over the same range (everything is an upsert). */
  async processRange(from: bigint, to: bigint): Promise<void> {
    const touched = newTouched();

    const fixedLogs = await this.fetchLogs([...fixed.keys()] as Address[], from, to);
    await this.handleLogs(fixedLogs, touched);

    // A share token is created and emits its first Transfer in the same transaction as PropertyCreated.
    // Re-scan this range for any share token we only just learned about.
    let fresh = [...touched.newShares];
    while (fresh.length > 0) {
      touched.newShares = new Set();
      const logs = await this.fetchLogs(fresh as Address[], from, to);
      await this.handleLogs(logs, touched);
      fresh = [...touched.newShares];
    }

    await this.refresh(touched);
  }

  private async fetchLogs(addresses: Address[], from: bigint, to: bigint): Promise<Log[]> {
    const out: Log[] = [];
    for (let i = 0; i < addresses.length; i += 50) {
      const chunk = addresses.slice(i, i + 50);
      out.push(...(await client.getLogs({ address: chunk, fromBlock: from, toBlock: to })));
    }
    return out.sort((a, b) =>
      a.blockNumber === b.blockNumber
        ? Number(a.logIndex) - Number(b.logIndex)
        : Number((a.blockNumber ?? 0n) - (b.blockNumber ?? 0n)),
    );
  }

  private async blockTime(n: bigint): Promise<number> {
    const cached = this.blockTimes.get(n);
    if (cached) return cached;
    const block = await client.getBlock({ blockNumber: n });
    const t = Number(block.timestamp);
    this.blockTimes.set(n, t);
    if (this.blockTimes.size > 5000) this.blockTimes.clear();
    return t;
  }

  /** Decode, store the raw event, and record which entities need a re-read. Order matters for group sets. */
  private async handleLogs(logs: Log[], touched: Touched): Promise<void> {
    const docs: EventDoc[] = [];

    for (const l of logs) {
      if (l.blockNumber == null || l.logIndex == null || !l.transactionHash) continue;
      const key = lower(l.address);
      const known = fixed.get(key) ?? (this.shares.has(key) ? { name: 'PropertyShares', abi: propertySharesAbi as Abi } : null);
      if (!known) continue;

      let decoded: { eventName?: string; args?: unknown };
      try {
        decoded = decodeEventLog({ abi: known.abi, data: l.data, topics: l.topics, strict: false });
      } catch {
        continue; // an event this app does not model (e.g. OpenZeppelin's OwnershipTransferred)
      }
      if (!decoded.eventName) continue;
      const args = (decoded.args ?? {}) as Record<string, unknown>;

      docs.push({
        _id: `${l.blockNumber}:${l.logIndex}`,
        contract: known.name,
        address: getAddress(l.address),
        event: decoded.eventName,
        args: plain(args) as Record<string, unknown>,
        blockNumber: Number(l.blockNumber),
        blockTimestamp: await this.blockTime(l.blockNumber),
        txHash: l.transactionHash,
        logIndex: Number(l.logIndex),
      });

      await this.route(known.name, decoded.eventName, args, key, touched);
    }

    if (docs.length > 0) {
      await this.db.c.events.bulkWrite(
        docs.map((d) => ({ replaceOne: { filter: { _id: d._id }, replacement: d, upsert: true } })),
        { ordered: false },
      );
    }
  }

  private async route(
    contract: string,
    event: string,
    a: Record<string, unknown>,
    addressKey: string,
    t: Touched,
  ): Promise<void> {
    switch (contract) {
      case 'SavingsVault':
        if (a.programId != null) t.programs.add(s(a.programId));
        if (a.planId != null) t.plans.add(s(a.planId));
        if (a.groupId != null && event !== 'PlanOpened') t.groups.add(s(a.groupId));
        if (event === 'PlanOpened' && a.groupId && s(a.groupId) !== '0') t.groups.add(s(a.groupId));
        if (event === 'TokenAllowed') {
          await this.db.c.tokens.updateOne(
            { _id: lower(s(a.token)) },
            { $set: { allowed: Boolean(a.allowed) } },
            { upsert: true },
          );
        }
        // Membership sets are order-sensitive, so they are applied here in log order.
        if (event === 'GroupCreated') {
          await this.db.c.groups.updateOne(
            { _id: s(a.groupId) },
            { $setOnInsert: { members: [], invited: [], planIds: [] } },
            { upsert: true },
          );
        }
        if (event === 'MemberInvited') {
          await this.db.c.groups.updateOne({ _id: s(a.groupId) }, { $addToSet: { invited: lower(s(a.user)) } }, { upsert: true });
        }
        if (event === 'MemberJoined') {
          await this.db.c.groups.updateOne(
            { _id: s(a.groupId) },
            { $addToSet: { members: lower(s(a.user)) }, $pull: { invited: lower(s(a.user)) } },
            { upsert: true },
          );
        }
        if (event === 'MemberLeft') {
          await this.db.c.groups.updateOne({ _id: s(a.groupId) }, { $pull: { members: lower(s(a.user)) } }, { upsert: true });
        }
        return;

      case 'PropertyFactory':
        if (event === 'PropertyCreated') {
          t.properties.add(s(a.tokenId));
          const sharesKey = lower(s(a.shares));
          if (!this.shares.has(sharesKey)) {
            this.shares.set(sharesKey, { tokenId: s(a.tokenId) });
            t.newShares.add(sharesKey);
          }
        }
        return;

      case 'PropertyNFT':
        if (a.tokenId != null) t.properties.add(s(a.tokenId));
        return;

      case 'ShareSale':
        if (a.propertyId != null) t.properties.add(s(a.propertyId));
        return;

      case 'ComplianceRegistry':
        if ((event === 'ApprovalSet' || event === 'FrozenSet') && a.user) t.compliance.add(lower(s(a.user)));
        return;

      case 'PropertyShares': {
        const prop = this.shares.get(addressKey);
        if (prop) t.properties.add(prop.tokenId);
        const bucket = t.holders.get(addressKey) ?? new Set<string>();
        if (event === 'Transfer') {
          for (const who of [a.from, a.to]) if (who && lower(s(who)) !== lower(zeroAddress)) bucket.add(lower(s(who)));
        }
        if (event === 'ForceTransferred') {
          bucket.add(lower(s(a.from)));
          bucket.add(lower(s(a.to)));
        }
        if (bucket.size > 0) t.holders.set(addressKey, bucket);
        return;
      }
    }
  }

  /* ---------------------------- state refresh ---------------------------- */

  private async refresh(t: Touched): Promise<void> {
    await inChunks([...t.programs], (id) => this.refreshProgram(id));
    await inChunks([...t.plans], (id) => this.refreshPlan(id));
    await inChunks([...t.groups], (id) => this.refreshGroup(id));
    await inChunks([...t.properties], (id) => this.refreshProperty(id));
    await inChunks([...t.compliance], (w) => this.refreshCompliance(w as Address));
    for (const [sharesAddr, holders] of t.holders) {
      const prop = this.shares.get(sharesAddr);
      if (!prop) continue;
      await inChunks([...holders], (h) => this.refreshHolding(sharesAddr as Address, prop.tokenId, h as Address));
    }
  }

  private async refreshProgram(id: string): Promise<void> {
    const p = await client.readContract({
      address: config.addr.vault,
      abi: savingsVaultAbi,
      functionName: 'getProgram',
      args: [BigInt(id)],
    });
    const block = await client.getBlockNumber();
    await this.db.c.programs.updateOne(
      { _id: id },
      {
        $set: {
          token: lower(p.token),
          name: p.name,
          enrollmentEnd: Number(p.enrollmentEnd),
          startTime: Number(p.startTime),
          maturityTime: Number(p.maturityTime),
          installmentCount: Number(p.installmentCount),
          installmentInterval: Number(p.installmentInterval),
          graceSeconds: Number(p.graceSeconds),
          earlyExitFeeBps: Number(p.earlyExitFeeBps),
          minTarget: s(p.minTarget),
          maxTarget: s(p.maxTarget),
          bonusPool: s(p.bonusPool),
          fundedPrincipal: s(p.fundedPrincipal),
          frozenBonus: s(p.frozenBonus),
          frozenFundedPrincipal: s(p.frozenFundedPrincipal),
          finalized: p.finalized,
          updatedAtBlock: Number(block),
        },
      },
      { upsert: true },
    );
  }

  private async refreshPlan(id: string): Promise<void> {
    const p = await client.readContract({
      address: config.addr.vault,
      abi: savingsVaultAbi,
      functionName: 'getPlan',
      args: [BigInt(id)],
    });
    await this.db.c.plans.updateOne(
      { _id: id },
      {
        $set: {
          owner: lower(p.owner),
          programId: s(p.programId),
          groupId: s(p.groupId),
          target: s(p.target),
          deposited: s(p.deposited),
          lastDepositAt: Number(p.lastDepositAt),
          state: Number(p.state),
        },
      },
      { upsert: true },
    );
  }

  private async refreshGroup(id: string): Promise<void> {
    const g = await client.readContract({
      address: config.addr.vault,
      abi: savingsVaultAbi,
      functionName: 'getGroup',
      args: [BigInt(id)],
    });
    await this.db.c.groups.updateOne(
      { _id: id },
      {
        $set: {
          creator: lower(g.creator),
          name: g.name,
          memberCount: Number(g.memberCount),
          planIds: g.planIds.map(s),
        },
        $setOnInsert: { members: [], invited: [] },
      },
      { upsert: true },
    );
  }

  private async refreshProperty(id: string): Promise<void> {
    const tokenId = BigInt(id);
    const info = await client.readContract({ address: config.addr.nft, abi: propertyNftAbi, functionName: 'getProperty', args: [tokenId] });
    const issuer = await client.readContract({ address: config.addr.nft, abi: propertyNftAbi, functionName: 'ownerOf', args: [tokenId] });
    const count = await client.readContract({ address: config.addr.nft, abi: propertyNftAbi, functionName: 'valuationCount', args: [tokenId] });

    const valuations: PropertyDoc['valuations'] = [];
    for (let i = 0n; i < count; i++) {
      const v = await client.readContract({ address: config.addr.nft, abi: propertyNftAbi, functionName: 'valuationAt', args: [tokenId, i] });
      valuations.push({ amount: s(v.amount), date: Number(v.date), reportHash: v.reportHash });
    }

    let shares: PropertyDoc['shares'] = null;
    let offering: PropertyDoc['offering'] = null;
    const sharesAddress = info.sharesToken === zeroAddress ? null : lower(info.sharesToken);

    if (sharesAddress) {
      const sa = info.sharesToken as Address;
      const [name, symbol, totalSupply, offeringClosed, manager, paymentToken] = await Promise.all([
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'name' }),
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'symbol' }),
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'totalSupply' }),
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'offeringClosed' }),
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'manager' }),
        client.readContract({ address: sa, abi: propertySharesAbi, functionName: 'paymentToken' }),
      ]);
      shares = { name, symbol, totalSupply: s(totalSupply), offeringClosed, manager: lower(manager), paymentToken: lower(paymentToken) };

      const o = await client.readContract({ address: config.addr.sale, abi: shareSaleAbi, functionName: 'offerings', args: [tokenId] });
      // [shares, paymentToken, pricePerShare, treasury, sharesRemaining, startTime, endTime, minPurchase, maxPerWallet, state, issuer]
      offering = {
        pricePerShare: s(o[2]),
        treasury: lower(o[3]),
        sharesRemaining: s(o[4]),
        startTime: Number(o[5]),
        endTime: Number(o[6]),
        minPurchase: s(o[7]),
        maxPerWallet: s(o[8]),
        state: Number(o[9]),
        issuer: lower(o[10]),
      };
    }

    await this.db.c.properties.updateOne(
      { _id: id },
      {
        $set: {
          issuer: lower(issuer),
          documentHash: info.documentHash,
          metadataURI: info.metadataURI,
          status: Number(info.status),
          sharesAddress,
          createdAt: Number(info.createdAt),
          valuations,
          shares,
          offering,
        },
      },
      { upsert: true },
    );
  }

  private async refreshHolding(sharesAddr: Address, tokenId: string, holder: Address): Promise<void> {
    const balance = await client.readContract({ address: sharesAddr, abi: propertySharesAbi, functionName: 'balanceOf', args: [holder] });
    await this.db.c.holdings.updateOne(
      { _id: `${lower(sharesAddr)}:${lower(holder)}` },
      { $set: { sharesAddress: lower(sharesAddr), tokenId, holder: lower(holder), balance: s(balance) } },
      { upsert: true },
    );
  }

  private async refreshCompliance(wallet: Address): Promise<void> {
    const [approvedUntil, frozen] = await Promise.all([
      client.readContract({ address: config.addr.registry, abi: complianceRegistryAbi, functionName: 'approvedUntil', args: [wallet] }),
      client.readContract({ address: config.addr.registry, abi: complianceRegistryAbi, functionName: 'frozen', args: [wallet] }),
    ]);
    await this.db.c.compliance.updateOne(
      { _id: lower(wallet) },
      { $set: { approvedUntil: Number(approvedUntil), frozen } },
      { upsert: true },
    );
  }
}

async function inChunks<T>(items: T[], fn: (item: T) => Promise<void>, size = 8): Promise<void> {
  for (let i = 0; i < items.length; i += size) {
    await Promise.all(items.slice(i, i + size).map(fn));
  }
}

export { chain };
