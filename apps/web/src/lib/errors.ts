import { BaseError, ContractFunctionRevertedError, UserRejectedRequestError } from 'viem';

/** Plain-English messages for the contracts' custom errors. Unknown names are shown as-is. */
const friendly: Record<string, string> = {
  EnrollmentClosed: 'Enrollment for this program has closed.',
  BelowMinTarget: 'Target is below the program minimum.',
  AboveMaxTarget: 'Target is above the program maximum.',
  ExceedsTarget: 'That deposit would go over your plan target.',
  PlanNotActive: 'This plan is no longer active.',
  NotPlanOwner: 'Only the plan owner can do that.',
  NotMatured: 'The program has not matured yet.',
  AlreadyFinalized: 'This program is already finalized.',
  NotFinalized: 'The program is not finalized yet.',
  GroupFull: 'This group already has the maximum number of members.',
  NotInvited: 'You have not been invited to this group.',
  NotApproved: 'This wallet is not approved (KYC) yet.',
  SaleNotApproved: 'The vault does not trust this sale contract.',
  SaleMisbehaved: 'The sale took a different amount than quoted. Nothing was spent.',
  SlippageExceeded: 'The price moved above your maximum.',
  EnforcedPause: 'Deposits are paused by the admin.',
  OwnableUnauthorizedAccount: 'Only the contract owner can do that.',
  ERC20InsufficientBalance: 'Not enough token balance.',
  ERC20InsufficientAllowance: 'Approve the token first.',
};

export function decodeError(err: unknown): string {
  if (err instanceof BaseError) {
    if (err.walk((e) => e instanceof UserRejectedRequestError)) return 'You cancelled the transaction.';
    const reverted = err.walk((e) => e instanceof ContractFunctionRevertedError);
    if (reverted instanceof ContractFunctionRevertedError) {
      const name = reverted.data?.errorName;
      if (name) return friendly[name] ?? `Reverted: ${name}`;
      if (reverted.reason) return reverted.reason;
    }
    return err.shortMessage;
  }
  return err instanceof Error ? err.message : String(err);
}
