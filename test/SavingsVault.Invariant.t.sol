// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {SavingsVault} from "../src/SavingsVault.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";

/// @notice Drives the vault with random (but valid-looking) user actions.
///         Reverting calls are expected and swallowed; the invariants check what must ALWAYS hold.
contract SavingsVaultHandler is Test {
    SavingsVault public immutable vault;
    MockUSDC public immutable usdc;
    uint256 public immutable programId;

    address[] public actors;
    uint256[] public planIds;

    // Ghost variables: running totals the contract itself does not keep.
    uint256 public ghostBonusPaid;
    bool public ghostBadPayout; // a withdrawal paid something other than principal + bonus
    bool public ghostBadExit; // an exit paid something other than refund

    constructor(SavingsVault _vault, MockUSDC _usdc, uint256 _programId, address[] memory _actors) {
        vault = _vault;
        usdc = _usdc;
        programId = _programId;
        for (uint256 i = 0; i < _actors.length; i++) {
            actors.push(_actors[i]);
        }
    }

    function planCount() external view returns (uint256) {
        return planIds.length;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }

    function _plan(uint256 seed) internal view returns (uint256) {
        return planIds[seed % planIds.length];
    }

    function openPlan(uint256 actorSeed, uint256 target) external {
        address actor = _actor(actorSeed);
        target = bound(target, 100e6, 10_000e6);
        vm.prank(actor);
        try vault.openPlan(programId, target, 0) returns (uint256 planId) {
            planIds.push(planId);
        } catch {}
    }

    function deposit(uint256 planSeed, uint256 amount) external {
        if (planIds.length == 0) return;
        uint256 planId = _plan(planSeed);
        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        amount = bound(amount, 1, plan.target);
        vm.prank(plan.owner);
        try vault.deposit(planId, amount) {} catch {}
    }

    function exitEarly(uint256 planSeed) external {
        if (planIds.length == 0) return;
        uint256 planId = _plan(planSeed);
        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        (uint256 refund,) = vault.previewExitRefund(planId);
        uint256 before = usdc.balanceOf(plan.owner);

        vm.prank(plan.owner);
        try vault.exitEarly(planId) {
            if (usdc.balanceOf(plan.owner) - before != refund) ghostBadExit = true;
        } catch {}
    }

    function withdraw(uint256 planSeed) external {
        if (planIds.length == 0) return;
        uint256 planId = _plan(planSeed);
        ISavingsVault.Plan memory plan = vault.getPlan(planId);

        // Finalize first (anyone may), so the preview below uses the frozen numbers.
        if (!vault.getProgram(programId).finalized && block.timestamp >= vault.getProgram(programId).maturityTime) {
            vault.finalizeProgram(programId);
        }
        (uint256 principal, uint256 bonus) = vault.previewMaturityPayout(planId);
        uint256 before = usdc.balanceOf(plan.owner);

        vm.prank(plan.owner);
        try vault.withdraw(planId) {
            if (usdc.balanceOf(plan.owner) - before != principal + bonus) ghostBadPayout = true;
            ghostBonusPaid += bonus;
        } catch {}
    }

    function finalize() external {
        try vault.finalizeProgram(programId) {} catch {}
    }

    function warp(uint256 secondsForward) external {
        secondsForward = bound(secondsForward, 0, 60 days);
        vm.warp(block.timestamp + secondsForward);
    }
}

contract SavingsVaultInvariantTest is SavingsVaultBase {
    SavingsVaultHandler internal handler;
    address[] internal actorList;

    function setUp() public override {
        super.setUp();
        actorList.push(alice);
        actorList.push(bob);
        actorList.push(carol);
        handler = new SavingsVaultHandler(vault, usdc, programId, actorList);

        targetContract(address(handler));

        // Only fuzz the handler's real actions (not inherited helper functions).
        bytes4[] memory selectors = new bytes4[](6);
        selectors[0] = SavingsVaultHandler.openPlan.selector;
        selectors[1] = SavingsVaultHandler.deposit.selector;
        selectors[2] = SavingsVaultHandler.exitEarly.selector;
        selectors[3] = SavingsVaultHandler.withdraw.selector;
        selectors[4] = SavingsVaultHandler.finalize.selector;
        selectors[5] = SavingsVaultHandler.warp.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
    }

    /// @dev Sum of `deposited` over all ACTIVE plans.
    function _sumActiveDeposits() internal view returns (uint256 sum) {
        uint256 n = vault.nextPlanId();
        for (uint256 id = 1; id < n; id++) {
            ISavingsVault.Plan memory p = vault.getPlan(id);
            if (p.state == ISavingsVault.PlanState.Active) sum += p.deposited;
        }
    }

    /// 1. SOLVENCY: the vault always holds enough to repay every active plan plus the unpaid bonus pool.
    function invariant_solvency() public view {
        ISavingsVault.Program memory prog = vault.getProgram(programId);
        uint256 unpaidBonus = prog.finalized ? prog.frozenBonus - handler.ghostBonusPaid() : prog.bonusPool;
        assertGe(usdc.balanceOf(address(vault)), _sumActiveDeposits() + unpaidBonus);
    }

    /// 2. A plan can never hold more than its target.
    function invariant_depositedNeverExceedsTarget() public view {
        uint256 n = vault.nextPlanId();
        for (uint256 id = 1; id < n; id++) {
            ISavingsVault.Plan memory p = vault.getPlan(id);
            assertLe(p.deposited, p.target);
        }
    }

    /// 3. Before finalize, fundedPrincipal equals the sum of targets of active, funded plans.
    ///    (After finalize it is a frozen snapshot: withdrawals deliberately do not change it.)
    function invariant_fundedPrincipalMatchesActiveFundedPlans() public view {
        ISavingsVault.Program memory prog = vault.getProgram(programId);
        if (prog.finalized) return;
        uint256 sum;
        uint256 n = vault.nextPlanId();
        for (uint256 id = 1; id < n; id++) {
            ISavingsVault.Plan memory p = vault.getPlan(id);
            if (p.state == ISavingsVault.PlanState.Active && p.deposited == p.target) sum += p.target;
        }
        assertEq(prog.fundedPrincipal, sum);
    }

    /// 4. A plan that is not active holds nothing, so nothing can be withdrawn twice.
    function invariant_closedAndExitedPlansAreEmpty() public view {
        uint256 n = vault.nextPlanId();
        for (uint256 id = 1; id < n; id++) {
            ISavingsVault.Plan memory p = vault.getPlan(id);
            if (p.state != ISavingsVault.PlanState.Active) assertEq(p.deposited, 0);
        }
    }

    /// 5. After finalize, the sum of bonuses paid never exceeds the frozen bonus.
    function invariant_bonusesPaidNeverExceedFrozenBonus() public view {
        ISavingsVault.Program memory prog = vault.getProgram(programId);
        if (prog.finalized) assertLe(handler.ghostBonusPaid(), prog.frozenBonus);
    }

    /// 6. Tokens only ever go to the plan owner or stay in the vault: nothing leaks, and every payout
    ///    equalled exactly what the contract said it would pay.
    function invariant_noTokensLeakAndPayoutsAreExact() public view {
        uint256 held = usdc.balanceOf(address(vault)) + usdc.balanceOf(owner);
        for (uint256 i = 0; i < actorList.length; i++) {
            held += usdc.balanceOf(actorList[i]);
        }
        assertEq(held, usdc.totalSupply());
        assertFalse(handler.ghostBadPayout());
        assertFalse(handler.ghostBadExit());
    }
}
