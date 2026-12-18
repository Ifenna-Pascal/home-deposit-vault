// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultPlansTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;

    /*//////////////////////////////////////////////////////////////
                               openPlan
    //////////////////////////////////////////////////////////////*/

    function test_openPlan_storesPlanAndIndexes() public {
        uint256 planId = _openPlan(alice, TARGET);

        assertEq(planId, 1);
        assertEq(vault.nextPlanId(), 2);

        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        assertEq(plan.owner, alice);
        assertEq(plan.programId, programId);
        assertEq(plan.groupId, 0);
        assertEq(plan.target, TARGET);
        assertEq(plan.deposited, 0);
        assertEq(plan.lastDepositAt, 0);
        assertEq(uint8(plan.state), uint8(ISavingsVault.PlanState.Active));

        assertEq(vault.planOfUserInProgram(alice, programId), planId);
        uint256[] memory ids = vault.getUserPlanIds(alice, 0, 10);
        assertEq(ids.length, 1);
        assertEq(ids[0], planId);
    }

    function test_openPlan_movesNoMoney() public {
        _openPlan(alice, TARGET);
        assertEq(usdc.balanceOf(address(vault)), 0);
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE);
    }

    function test_openPlan_emitsEvent() public {
        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.PlanOpened(1, programId, alice, TARGET, 0);
        _openPlan(alice, TARGET);
    }

    function test_openPlan_idsIncreaseAcrossUsers() public {
        assertEq(_openPlan(alice, TARGET), 1);
        assertEq(_openPlan(bob, TARGET), 2);
        assertEq(_openPlan(carol, TARGET), 3);
    }

    function test_openPlan_allowedAtExactEnrollmentEnd() public {
        _warpTo(vault.getProgram(programId).enrollmentEnd);
        _openPlan(alice, TARGET);
    }

    function test_openPlan_revertsOneSecondAfterEnrollmentEnd() public {
        _warpTo(vault.getProgram(programId).enrollmentEnd + 1);
        vm.expectRevert(ISavingsVault.EnrollmentClosed.selector);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, 0);
    }

    function test_openPlan_revertsBelowMinTarget() public {
        vm.expectRevert(ISavingsVault.TargetOutOfRange.selector);
        vm.prank(alice);
        vault.openPlan(programId, 100 * USDC - 1, 0);
    }

    function test_openPlan_revertsAboveMaxTarget() public {
        vm.expectRevert(ISavingsVault.TargetOutOfRange.selector);
        vm.prank(alice);
        vault.openPlan(programId, 10_000 * USDC + 1, 0);
    }

    function test_openPlan_allowsExactMinAndMax() public {
        _openPlan(alice, 100 * USDC);
        _openPlan(bob, 10_000 * USDC);
    }

    function test_openPlan_secondPlanInSameProgramReverts() public {
        _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.AlreadyHasPlan.selector);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, 0);
    }

    function test_openPlan_sameUserCanJoinADifferentProgram() public {
        _openPlan(alice, TARGET);

        vm.prank(owner);
        uint256 program2 = vault.createProgram(_defaultParams());

        vm.prank(alice);
        uint256 plan2 = vault.openPlan(program2, TARGET, 0);
        assertEq(plan2, 2);
        assertEq(vault.getUserPlanIds(alice, 0, 10).length, 2);
    }

    function test_openPlan_revertsForUnknownProgram() public {
        vm.expectRevert(ISavingsVault.ProgramNotFound.selector);
        vm.prank(alice);
        vault.openPlan(99, TARGET, 0);

        vm.expectRevert(ISavingsVault.ProgramNotFound.selector);
        vm.prank(alice);
        vault.openPlan(0, TARGET, 0);
    }

    function test_openPlan_revertsIfNotGroupMember() public {
        vm.expectRevert(ISavingsVault.NotGroupMember.selector);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, 1); // group 1 does not exist
    }

    function test_openPlan_revertsWhenPaused() public {
        vm.prank(owner);
        vault.pauseDeposits();
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, 0);
    }

    /*//////////////////////////////////////////////////////////////
                                deposit
    //////////////////////////////////////////////////////////////*/

    function test_deposit_movesTokensAndUpdatesPlan() public {
        uint256 planId = _openPlan(alice, TARGET);

        _deposit(alice, planId, 100 * USDC);

        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE - 100 * USDC);
        assertEq(usdc.balanceOf(address(vault)), 100 * USDC);
        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        assertEq(plan.deposited, 100 * USDC);
        assertEq(plan.lastDepositAt, block.timestamp);
    }

    function test_deposit_emitsEvent() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.Deposited(planId, programId, alice, 100 * USDC, 100 * USDC);
        _deposit(alice, planId, 100 * USDC);
    }

    function test_deposit_twoPartialDepositsAdd() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 400 * USDC);
        _deposit(alice, planId, 300 * USDC);
        assertEq(vault.getPlan(planId).deposited, 700 * USDC);
    }

    function test_deposit_partialDoesNotFundPlan() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, TARGET - 1);
        assertEq(vault.getProgram(programId).fundedPrincipal, 0);
    }

    function test_deposit_reachingTargetAddsToFundedPrincipal() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 400 * USDC);
        _deposit(alice, planId, 800 * USDC);
        assertEq(vault.getProgram(programId).fundedPrincipal, TARGET);

        uint256 bobPlan = _openAndFund(bob, 500 * USDC);
        assertEq(vault.getProgram(programId).fundedPrincipal, TARGET + 500 * USDC);
        assertEq(bobPlan, 2);
    }

    function test_deposit_revertsForNonOwner() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        vm.prank(bob);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_revertsOnZero() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.ZeroAmount.selector);
        vm.prank(alice);
        vault.deposit(planId, 0);
    }

    function test_deposit_revertsWhenOverTargetByOne() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.ExceedsTarget.selector);
        vm.prank(alice);
        vault.deposit(planId, TARGET + 1);
    }

    function test_deposit_revertsWhenAlreadyFunded() public {
        uint256 planId = _openAndFund(alice, TARGET);
        vm.expectRevert(ISavingsVault.ExceedsTarget.selector);
        vm.prank(alice);
        vault.deposit(planId, 1);
    }

    function test_deposit_revertsHugeAmountWithoutOverflow() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.expectRevert(ISavingsVault.ExceedsTarget.selector);
        vm.prank(alice);
        vault.deposit(planId, type(uint256).max);
    }

    function test_deposit_oneSecondBeforeMaturityWorks() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_maturity() - 1);
        _deposit(alice, planId, 1 * USDC);
    }

    function test_deposit_revertsAtMaturity() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_maturity());
        vm.expectRevert(ISavingsVault.ProgramEnded.selector);
        vm.prank(alice);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_revertsWhenPaused() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.prank(owner);
        vault.pauseDeposits();
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vm.prank(alice);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_worksAgainAfterUnpause() public {
        uint256 planId = _openPlan(alice, TARGET);
        vm.startPrank(owner);
        vault.pauseDeposits();
        vault.unpauseDeposits();
        vm.stopPrank();
        _deposit(alice, planId, 1 * USDC);
    }

    function test_deposit_revertsForUnknownPlan() public {
        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vm.prank(alice);
        vault.deposit(99, 1 * USDC);

        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vm.prank(alice);
        vault.deposit(0, 1 * USDC);
    }

    function test_deposit_revertsForExitedPlan() public {
        uint256 planId = _openPlan(alice, TARGET);
        _exit(alice, planId);
        vm.expectRevert(ISavingsVault.PlanNotActive.selector);
        vm.prank(alice);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_revertsWithoutBalance() public {
        address dave = makeAddr("dave");
        vm.prank(dave);
        usdc.approve(address(vault), type(uint256).max);
        vm.prank(dave);
        uint256 planId = vault.openPlan(programId, TARGET, 0);

        vm.expectRevert(); // ERC20InsufficientBalance from the token
        vm.prank(dave);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_revertsWithoutAllowance() public {
        address dave = makeAddr("dave");
        usdc.mint(dave, 1_000 * USDC);
        vm.prank(dave);
        uint256 planId = vault.openPlan(programId, TARGET, 0);

        vm.expectRevert(); // ERC20InsufficientAllowance from the token
        vm.prank(dave);
        vault.deposit(planId, 1 * USDC);
    }

    function test_deposit_failedTransferLeavesNoTrace() public {
        address dave = makeAddr("dave");
        vm.prank(dave);
        uint256 planId = vault.openPlan(programId, TARGET, 0);
        vm.prank(dave);
        try vault.deposit(planId, 1 * USDC) {
            fail();
        } catch {}
        assertEq(vault.getPlan(planId).deposited, 0);
        assertEq(vault.getProgram(programId).fundedPrincipal, 0);
    }

    /*//////////////////////////////////////////////////////////////
                                  fuzz
    //////////////////////////////////////////////////////////////*/

    /// @dev Whatever the deposit sequence, `deposited` never exceeds `target`.
    function testFuzz_deposit_neverExceedsTarget(uint256 a, uint256 b, uint256 c) public {
        uint256 target = 5_000 * USDC;
        uint256 planId = _openPlan(alice, target);

        uint256[3] memory amounts = [a, b, c];
        for (uint256 i = 0; i < 3; i++) {
            uint256 amount = bound(amounts[i], 1, target);
            uint256 remaining = target - vault.getPlan(planId).deposited;
            if (amount <= remaining) {
                _deposit(alice, planId, amount);
            } else {
                vm.expectRevert(ISavingsVault.ExceedsTarget.selector);
                vm.prank(alice);
                vault.deposit(planId, amount);
            }
            assertLe(vault.getPlan(planId).deposited, target);
        }
    }
}
