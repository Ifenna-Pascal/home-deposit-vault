// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultExitTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;

    function test_exit_returnsDepositMinusFee() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 1_000 * USDC);

        _exit(alice, planId);

        // 5% of 1,000 USDC = 50 USDC fee
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE - 50 * USDC);
        assertEq(usdc.balanceOf(address(vault)), 50 * USDC);
    }

    function test_exit_feeLandsInBonusPool() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 1_000 * USDC);
        _exit(alice, planId);
        assertEq(vault.getProgram(programId).bonusPool, 50 * USDC);
    }

    function test_exit_flipsStateAndZeroesDeposit() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 1_000 * USDC);
        _exit(alice, planId);

        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        assertEq(plan.deposited, 0);
        assertEq(uint8(plan.state), uint8(ISavingsVault.PlanState.Exited));
    }

    function test_exit_emitsEvent() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 1_000 * USDC);
        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.ExitedEarly(planId, programId, alice, 950 * USDC, 50 * USDC);
        _exit(alice, planId);
    }

    function test_exit_feeMathWithOddNumbers() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 333); // 333 smallest units

        _exit(alice, planId);

        // fee = 333 * 500 / 10000 = 16 (16.65 rounded down); refund = 317
        assertEq(vault.getProgram(programId).bonusPool, 16);
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE - 16);
    }

    function test_exit_tinyDepositPaysNoFeeButStillExits() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 19); // 19 * 500 / 10000 = 0
        _exit(alice, planId);
        assertEq(vault.getProgram(programId).bonusPool, 0);
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE);
    }

    function test_exit_withZeroDepositWorksAndChargesNothing() public {
        uint256 planId = _openPlan(alice, TARGET);
        _exit(alice, planId);
        assertEq(uint8(vault.getPlan(planId).state), uint8(ISavingsVault.PlanState.Exited));
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE);
        assertEq(vault.getProgram(programId).bonusPool, 0);
    }

    function test_exit_fundedPlanReducesFundedPrincipal() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        _openAndFund(bob, 500 * USDC);
        assertEq(vault.getProgram(programId).fundedPrincipal, TARGET + 500 * USDC);

        _exit(alice, alicePlan);
        assertEq(vault.getProgram(programId).fundedPrincipal, 500 * USDC);
    }

    function test_exit_unfundedPlanLeavesFundedPrincipalAlone() public {
        _openAndFund(bob, 500 * USDC);
        uint256 alicePlan = _openPlan(alice, TARGET);
        _deposit(alice, alicePlan, 600 * USDC);

        _exit(alice, alicePlan);
        assertEq(vault.getProgram(programId).fundedPrincipal, 500 * USDC);
    }

    function test_exit_secondExitReverts() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 100 * USDC);
        _exit(alice, planId);
        vm.expectRevert(ISavingsVault.PlanNotActive.selector);
        vm.prank(alice);
        vault.exitEarly(planId);
    }

    function test_exit_nonOwnerReverts() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        vm.prank(bob);
        vault.exitEarly(planId);
    }

    function test_exit_unknownPlanReverts() public {
        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vm.prank(alice);
        vault.exitEarly(1);
    }

    function test_exit_oneSecondBeforeMaturityWorks() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 100 * USDC);
        _warpTo(_maturity() - 1);
        _exit(alice, planId);
    }

    function test_exit_atMaturityReverts() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_maturity());
        vm.expectRevert(ISavingsVault.ProgramEnded.selector);
        vm.prank(alice);
        vault.exitEarly(planId);
    }

    function test_exit_worksWhileDepositsArePaused() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 100 * USDC);
        vm.prank(owner);
        vault.pauseDeposits();

        _exit(alice, planId); // must NOT revert: exits can never be paused
        assertEq(uint8(vault.getPlan(planId).state), uint8(ISavingsVault.PlanState.Exited));
    }

    function test_exit_cannotReopenPlanInSameProgram() public {
        uint256 planId = _openPlan(alice, TARGET);
        _exit(alice, planId);
        vm.expectRevert(ISavingsVault.AlreadyHasPlan.selector);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, 0);
    }

    function test_previewExitRefund_matchesRealExit() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 777 * USDC);

        (uint256 refund, uint256 fee) = vault.previewExitRefund(planId);
        uint256 before = usdc.balanceOf(alice);
        _exit(alice, planId);

        assertEq(usdc.balanceOf(alice) - before, refund);
        assertEq(vault.getProgram(programId).bonusPool, fee);
        assertEq(refund + fee, 777 * USDC);
    }

    function test_previewExitRefund_zeroForInactivePlan() public {
        uint256 planId = _openPlan(alice, TARGET);
        _exit(alice, planId);
        (uint256 refund, uint256 fee) = vault.previewExitRefund(planId);
        assertEq(refund, 0);
        assertEq(fee, 0);
    }

    function test_exit_zeroFeeProgramRefundsEverything() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.earlyExitFeeBps = 0;
        vm.prank(owner);
        uint256 freeProgram = vault.createProgram(p);

        vm.prank(alice);
        uint256 planId = vault.openPlan(freeProgram, TARGET, 0);
        vm.prank(alice);
        vault.deposit(planId, 400 * USDC);
        vm.prank(alice);
        vault.exitEarly(planId);

        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE);
        assertEq(vault.getProgram(freeProgram).bonusPool, 0);
    }

    /*//////////////////////////////////////////////////////////////
                                  fuzz
    //////////////////////////////////////////////////////////////*/

    /// @dev For any fee and amount: refund + fee == deposited, and the user never gains.
    function testFuzz_exit_refundPlusFeeEqualsDeposit(uint16 feeBps, uint256 amount) public {
        feeBps = uint16(bound(feeBps, 0, 1000));
        amount = bound(amount, 1, 5_000 * USDC);

        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.earlyExitFeeBps = feeBps;
        vm.prank(owner);
        uint256 pid = vault.createProgram(p);

        vm.prank(alice);
        uint256 planId = vault.openPlan(pid, 5_000 * USDC, 0);
        vm.prank(alice);
        vault.deposit(planId, amount);

        (uint256 refund, uint256 fee) = vault.previewExitRefund(planId);
        assertEq(refund + fee, amount);
        assertLe(fee, (amount * 1000) / 10_000);

        uint256 before = usdc.balanceOf(alice);
        vm.prank(alice);
        vault.exitEarly(planId);

        assertEq(usdc.balanceOf(alice) - before, refund);
        assertEq(vault.getProgram(pid).bonusPool, fee);
    }
}
