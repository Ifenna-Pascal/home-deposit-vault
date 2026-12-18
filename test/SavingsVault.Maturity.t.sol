// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultMaturityTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;

    function _balance(address who) internal view returns (uint256) {
        return usdc.balanceOf(who);
    }

    /*//////////////////////////////////////////////////////////////
                             finalizeProgram
    //////////////////////////////////////////////////////////////*/

    function test_finalize_revertsBeforeMaturity() public {
        _warpTo(_maturity() - 1);
        vm.expectRevert(ISavingsVault.NotMatured.selector);
        vault.finalizeProgram(programId);
    }

    function test_finalize_anyoneCanCallAtMaturity() public {
        _warpTo(_maturity());
        vm.prank(bob); // a stranger
        vault.finalizeProgram(programId);
        assertTrue(vault.getProgram(programId).finalized);
    }

    function test_finalize_snapshotsPoolAndFundedPrincipal() public {
        _openAndFund(alice, TARGET);
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan); // 5% of 1,200 = 60 USDC fee

        _warpTo(_maturity());
        vm.expectEmit(true, false, false, true, address(vault));
        emit ISavingsVault.ProgramFinalized(programId, 60 * USDC, TARGET);
        vault.finalizeProgram(programId);

        ISavingsVault.Program memory prog = vault.getProgram(programId);
        assertEq(prog.frozenBonus, 60 * USDC);
        assertEq(prog.frozenFundedPrincipal, TARGET);
        assertTrue(prog.finalized);
    }

    function test_finalize_twiceReverts() public {
        _warpTo(_maturity());
        vault.finalizeProgram(programId);
        vm.expectRevert(ISavingsVault.AlreadyFinalized.selector);
        vault.finalizeProgram(programId);
    }

    function test_finalize_unknownProgramReverts() public {
        vm.expectRevert(ISavingsVault.ProgramNotFound.selector);
        vault.finalizeProgram(42);
    }

    /*//////////////////////////////////////////////////////////////
                                withdraw
    //////////////////////////////////////////////////////////////*/

    function test_withdraw_revertsBeforeMaturity() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity() - 1);
        vm.expectRevert(ISavingsVault.NotMatured.selector);
        vm.prank(alice);
        vault.withdraw(planId);
    }

    function test_withdraw_noBonusReturnsExactlyThePrincipal() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        _withdraw(alice, planId);
        assertEq(_balance(alice), INITIAL_BALANCE);
        assertEq(_balance(address(vault)), 0);
    }

    function test_withdraw_emitsEvent() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);
        _warpTo(_maturity());

        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.Withdrawn(alicePlan, programId, alice, TARGET, 60 * USDC);
        _withdraw(alice, alicePlan);
    }

    function test_withdraw_closesPlanAndZeroesDeposit() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        _withdraw(alice, planId);
        ISavingsVault.Plan memory plan = vault.getPlan(planId);
        assertEq(plan.deposited, 0);
        assertEq(uint8(plan.state), uint8(ISavingsVault.PlanState.Closed));
    }

    function test_withdraw_finalizesAutomaticallyIfNobodyDid() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        assertFalse(vault.getProgram(programId).finalized);
        _withdraw(alice, planId);
        assertTrue(vault.getProgram(programId).finalized);
    }

    function test_withdraw_twiceReverts() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        _withdraw(alice, planId);
        vm.expectRevert(ISavingsVault.PlanNotActive.selector);
        vm.prank(alice);
        vault.withdraw(planId);
    }

    function test_withdraw_afterEarlyExitReverts() public {
        uint256 planId = _openPlan(alice, TARGET);
        _exit(alice, planId);
        _warpTo(_maturity());
        vm.expectRevert(ISavingsVault.PlanNotActive.selector);
        vm.prank(alice);
        vault.withdraw(planId);
    }

    function test_withdraw_nonOwnerReverts() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        vm.prank(bob);
        vault.withdraw(planId);
    }

    function test_withdraw_unknownPlanReverts() public {
        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vm.prank(alice);
        vault.withdraw(5);
    }

    function test_withdraw_worksWhileDepositsArePaused() public {
        uint256 planId = _openAndFund(alice, TARGET);
        _warpTo(_maturity());
        vm.prank(owner);
        vault.pauseDeposits();
        _withdraw(alice, planId); // withdrawals can never be paused
        assertEq(_balance(alice), INITIAL_BALANCE);
    }

    function test_withdraw_emptyPlanClosesWithNoTransfer() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_maturity());
        _withdraw(alice, planId);
        assertEq(_balance(alice), INITIAL_BALANCE);
        assertEq(uint8(vault.getPlan(planId).state), uint8(ISavingsVault.PlanState.Closed));
    }

    /*//////////////////////////////////////////////////////////////
                              bonus maths
    //////////////////////////////////////////////////////////////*/

    function test_bonus_fundedStayerGetsAllOfPoolWhenAlone() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan); // 60 USDC into the pool

        _warpTo(_maturity());
        _withdraw(alice, alicePlan);

        assertEq(_balance(alice), INITIAL_BALANCE + 60 * USDC);
    }

    function test_bonus_unfundedStayerGetsNone() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        uint256 bobPlan = _openPlan(bob, TARGET);
        _deposit(bob, bobPlan, 600 * USDC); // stays, but not fully funded
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan); // 60 USDC pool

        _warpTo(_maturity());
        _withdraw(alice, alicePlan);
        _withdraw(bob, bobPlan);

        assertEq(_balance(alice), INITIAL_BALANCE + 60 * USDC); // takes the whole pool
        assertEq(_balance(bob), INITIAL_BALANCE); // principal back, no bonus
        assertEq(_balance(address(vault)), 0);
    }

    function test_bonus_twoStayersSplitProRataToTarget() public {
        uint256 alicePlan = _openAndFund(alice, 1_200 * USDC);
        uint256 bobPlan = _openAndFund(bob, 3_600 * USDC);
        uint256 carolPlan = _openAndFund(carol, 1_200 * USDC);
        _exit(carol, carolPlan); // 60 USDC pool; funded principal = 4,800

        _warpTo(_maturity());
        _withdraw(alice, alicePlan);
        _withdraw(bob, bobPlan);

        // alice: 60 * 1200 / 4800 = 15 ; bob: 60 * 3600 / 4800 = 45
        assertEq(_balance(alice), INITIAL_BALANCE + 15 * USDC);
        assertEq(_balance(bob), INITIAL_BALANCE + 45 * USDC);
        assertEq(_balance(address(vault)), 0);
    }

    function test_bonus_roundingDustStaysTinyInVault() public {
        address erin = _newUser("erin");
        uint256 alicePlan = _openAndFund(alice, 1_000 * USDC);
        uint256 bobPlan = _openAndFund(bob, 1_000 * USDC);
        uint256 carolPlan = _openAndFund(carol, 1_000 * USDC);

        vm.prank(erin);
        uint256 erinPlan = vault.openPlan(programId, 2_000 * USDC, 0);
        vm.prank(erin);
        vault.deposit(erinPlan, 2_000 * USDC);
        vm.prank(erin);
        vault.exitEarly(erinPlan); // 5% of 2,000 = 100 USDC pool

        _warpTo(_maturity());
        _withdraw(alice, alicePlan);
        _withdraw(bob, bobPlan);
        _withdraw(carol, carolPlan);

        // 100e6 * 1000e6 / 3000e6 = 33,333,333 each (rounded down) -> 1 unit of dust remains.
        assertEq(_balance(alice), INITIAL_BALANCE + 33_333_333);
        assertEq(_balance(address(vault)), 1);
    }

    function test_bonus_noStayersLeavesPoolUntouchedUntilSweep() public {
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);
        _warpTo(_maturity());
        vault.finalizeProgram(programId);
        ISavingsVault.Program memory prog = vault.getProgram(programId);
        assertEq(prog.frozenFundedPrincipal, 0);
        assertEq(prog.frozenBonus, 60 * USDC);
        assertEq(_balance(address(vault)), 60 * USDC);
    }

    /*//////////////////////////////////////////////////////////////
                          sweepUnclaimedBonus
    //////////////////////////////////////////////////////////////*/

    function _stranded() internal returns (uint256 alicePlan) {
        // Carol funds fully then exits (60 USDC fee). Alice stays but is NOT fully funded.
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);
        alicePlan = _openPlan(alice, TARGET);
        _deposit(alice, alicePlan, 600 * USDC);
        _warpTo(_maturity());
    }

    function test_sweep_sendsStrandedPoolToOwner() public {
        uint256 alicePlan = _stranded();
        vault.finalizeProgram(programId);

        vm.expectEmit(true, true, false, true, address(vault));
        emit ISavingsVault.UnclaimedBonusSwept(programId, owner, 60 * USDC);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);

        assertEq(_balance(owner), 60 * USDC);

        // Alice's principal is untouched.
        _withdraw(alice, alicePlan);
        assertEq(_balance(alice), INITIAL_BALANCE);
        assertEq(_balance(address(vault)), 0);
    }

    function test_sweep_revertsBeforeFinalize() public {
        _stranded();
        vm.expectRevert(ISavingsVault.NotFinalized.selector);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);
    }

    function test_sweep_revertsIfAnyFundedPlanIsOwedTheBonus() public {
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);
        _openAndFund(alice, TARGET); // funded stayer: the pool is hers
        _warpTo(_maturity());
        vault.finalizeProgram(programId);

        vm.expectRevert(ISavingsVault.BonusStillOwed.selector);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);
    }

    function test_sweep_twiceReverts() public {
        _stranded();
        vault.finalizeProgram(programId);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);
        vm.expectRevert(ISavingsVault.NothingToSweep.selector);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);
    }

    function test_sweep_revertsWhenPoolIsEmpty() public {
        _openPlan(alice, TARGET);
        _warpTo(_maturity());
        vault.finalizeProgram(programId);
        vm.expectRevert(ISavingsVault.NothingToSweep.selector);
        vm.prank(owner);
        vault.sweepUnclaimedBonus(programId);
    }

    function test_sweep_onlyOwner() public {
        _stranded();
        vault.finalizeProgram(programId);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, alice));
        vm.prank(alice);
        vault.sweepUnclaimedBonus(programId);
    }

    /*//////////////////////////////////////////////////////////////
                         previewMaturityPayout
    //////////////////////////////////////////////////////////////*/

    function test_previewPayout_usesLiveNumbersBeforeFinalize() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);

        (uint256 principal, uint256 bonus) = vault.previewMaturityPayout(alicePlan);
        assertEq(principal, TARGET);
        assertEq(bonus, 60 * USDC);
    }

    function test_previewPayout_matchesRealWithdrawal() public {
        uint256 alicePlan = _openAndFund(alice, TARGET);
        uint256 carolPlan = _openAndFund(carol, TARGET);
        _exit(carol, carolPlan);
        _warpTo(_maturity());
        vault.finalizeProgram(programId);

        (uint256 principal, uint256 bonus) = vault.previewMaturityPayout(alicePlan);
        uint256 before = _balance(alice);
        _withdraw(alice, alicePlan);
        assertEq(_balance(alice) - before, principal + bonus);
    }

    function test_previewPayout_unfundedHasNoBonusAndInactiveIsZero() public {
        uint256 bobPlan = _openPlan(bob, TARGET);
        _deposit(bob, bobPlan, 100 * USDC);
        (uint256 principal, uint256 bonus) = vault.previewMaturityPayout(bobPlan);
        assertEq(principal, 100 * USDC);
        assertEq(bonus, 0);

        _exit(bob, bobPlan);
        (principal, bonus) = vault.previewMaturityPayout(bobPlan);
        assertEq(principal, 0);
        assertEq(bonus, 0);
    }

    /*//////////////////////////////////////////////////////////////
                                  fuzz
    //////////////////////////////////////////////////////////////*/

    /// @dev Whatever the targets, paid bonuses never exceed the frozen pool, and dust stays below 3 units.
    function testFuzz_bonus_neverPaysMoreThanThePool(uint256 tA, uint256 tB, uint256 tC, uint256 exitAmount) public {
        tA = bound(tA, 100 * USDC, 10_000 * USDC);
        tB = bound(tB, 100 * USDC, 10_000 * USDC);
        tC = bound(tC, 100 * USDC, 10_000 * USDC);
        exitAmount = bound(exitAmount, 1, 10_000 * USDC);

        address erin = _newUser("erin");
        uint256 planA = _openAndFund(alice, tA);
        uint256 planB = _openAndFund(bob, tB);
        uint256 planC = _openAndFund(carol, tC);

        vm.prank(erin);
        uint256 erinPlan = vault.openPlan(programId, 10_000 * USDC, 0);
        vm.prank(erin);
        vault.deposit(erinPlan, exitAmount);
        vm.prank(erin);
        vault.exitEarly(erinPlan);

        _warpTo(_maturity());
        vault.finalizeProgram(programId);
        uint256 pool = vault.getProgram(programId).frozenBonus;

        uint256 beforeA = _balance(alice);
        uint256 beforeB = _balance(bob);
        uint256 beforeC = _balance(carol);
        _withdraw(alice, planA);
        _withdraw(bob, planB);
        _withdraw(carol, planC);

        uint256 paid = (_balance(alice) - beforeA - tA) + (_balance(bob) - beforeB - tB)
            + (_balance(carol) - beforeC - tC);

        assertLe(paid, pool);
        assertLe(pool - paid, 2); // rounding dust: < 1 unit per stayer
        assertEq(_balance(address(vault)), pool - paid);
    }
}
