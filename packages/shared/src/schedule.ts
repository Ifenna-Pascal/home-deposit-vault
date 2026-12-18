/**
 * TypeScript port of src/libraries/ScheduleLib.sol and SavingsVault._statusOf.
 * Used by the API and the web app to show a plan's live status without an RPC call.
 * Keep it in sync with the Solidity library (all maths is bigint, rounding down).
 */

export type PlanStatus = 'NotStarted' | 'OnTrack' | 'Late' | 'Funded' | 'Exited' | 'Closed';

/** Mirrors the Solidity enum order of PlanState: Active, Exited, Closed. */
export const PLAN_STATES = ['Active', 'Exited', 'Closed'] as const;
export type PlanState = (typeof PLAN_STATES)[number];

export interface ScheduleProgram {
  startTime: bigint;
  installmentInterval: bigint;
  installmentCount: bigint;
  graceSeconds: bigint;
}

/** Installments due at time t: 0 before start, else min(count, floor((t - start) / interval) + 1). */
export function installmentsDue(p: ScheduleProgram, t: bigint): bigint {
  if (t < p.startTime) return 0n;
  const due = (t - p.startTime) / p.installmentInterval + 1n;
  return due > p.installmentCount ? p.installmentCount : due;
}

/** How much should be saved by t, with no grace period. */
export function expectedBy(target: bigint, p: ScheduleProgram, t: bigint): bigint {
  return (target * installmentsDue(p, t)) / p.installmentCount;
}

/** How much must be saved by t to count as on track (a payment is late only after its grace). */
export function requiredBy(target: bigint, p: ScheduleProgram, t: bigint): bigint {
  const effective = t >= p.graceSeconds ? t - p.graceSeconds : 0n;
  return expectedBy(target, p, effective);
}

export function planStatus(
  plan: { state: PlanState; deposited: bigint; target: bigint },
  program: ScheduleProgram,
  now: bigint,
): PlanStatus {
  if (plan.state === 'Exited') return 'Exited';
  if (plan.state === 'Closed') return 'Closed';
  if (plan.deposited === plan.target) return 'Funded';
  if (now < program.startTime) return 'NotStarted';
  return plan.deposited >= requiredBy(plan.target, program, now) ? 'OnTrack' : 'Late';
}
