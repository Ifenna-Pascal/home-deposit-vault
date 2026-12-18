// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {ScheduleLib} from "../src/libraries/ScheduleLib.sol";

/// @dev Exposes the internal library functions so they can be tested directly.
contract ScheduleHarness {
    function installmentsDue(uint64 s, uint32 i, uint16 c, uint256 t) external pure returns (uint256) {
        return ScheduleLib.installmentsDue(s, i, c, t);
    }

    function expectedBy(uint256 target, uint64 s, uint32 i, uint16 c, uint256 t) external pure returns (uint256) {
        return ScheduleLib.expectedBy(target, s, i, c, t);
    }

    function requiredBy(uint256 target, uint64 s, uint32 i, uint16 c, uint32 g, uint256 t)
        external
        pure
        returns (uint256)
    {
        return ScheduleLib.requiredBy(target, s, i, c, g, t);
    }
}

/// @notice Pure schedule math, with every boundary: before start, exactly at start,
///         exactly on a due time, one second after grace, after maturity.
contract ScheduleLibTest is Test {
    ScheduleHarness internal h = new ScheduleHarness();

    // start = 1000, interval = 100, count = 4 -> matures at 1400.
    uint64 internal constant S = 1000;
    uint32 internal constant I = 100;
    uint16 internal constant C = 4;

    function test_due_zeroBeforeStart() public view {
        assertEq(h.installmentsDue(S, I, C, 0), 0);
        assertEq(h.installmentsDue(S, I, C, 999), 0);
    }

    function test_due_firstInstallmentExactlyAtStart() public view {
        assertEq(h.installmentsDue(S, I, C, 1000), 1);
        assertEq(h.installmentsDue(S, I, C, 1099), 1);
    }

    function test_due_exactlyOnDueTimeAdvances() public view {
        assertEq(h.installmentsDue(S, I, C, 1100), 2);
        assertEq(h.installmentsDue(S, I, C, 1199), 2);
        assertEq(h.installmentsDue(S, I, C, 1200), 3);
        assertEq(h.installmentsDue(S, I, C, 1299), 3);
        assertEq(h.installmentsDue(S, I, C, 1300), 4);
    }

    function test_due_cappedAtCountAfterMaturity() public view {
        assertEq(h.installmentsDue(S, I, C, 1399), 4);
        assertEq(h.installmentsDue(S, I, C, 1400), 4);
        assertEq(h.installmentsDue(S, I, C, 1_000_000), 4);
    }

    function test_expected_roundsDown() public view {
        // target 1000 over 3 installments: 333, 666, 1000
        assertEq(h.expectedBy(1000, S, I, 3, 1000), 333);
        assertEq(h.expectedBy(1000, S, I, 3, 1100), 666);
        assertEq(h.expectedBy(1000, S, I, 3, 1200), 1000);
    }

    function test_expected_isFullTargetAfterMaturity() public view {
        assertEq(h.expectedBy(1000, S, I, C, 99_999), 1000);
    }

    function test_required_graceDelaysEachInstallment() public view {
        uint32 g = 10;
        // installment 2 is due at 1100 but only REQUIRED once grace has passed (1110).
        assertEq(h.requiredBy(1000, S, I, C, g, 1109), 250); // still just installment 1
        assertEq(h.requiredBy(1000, S, I, C, g, 1110), 500); // one second... exactly grace later
        assertEq(h.requiredBy(1000, S, I, C, g, 1111), 500);
    }

    function test_required_zeroInsideFirstGraceWindow() public view {
        uint32 g = 10;
        assertEq(h.requiredBy(1000, S, I, C, g, 1000), 0); // start: nothing late yet
        assertEq(h.requiredBy(1000, S, I, C, g, 1009), 0);
        assertEq(h.requiredBy(1000, S, I, C, g, 1010), 250); // one second after grace
    }

    function test_required_timeSmallerThanGraceTreatedAsZero() public view {
        assertEq(h.requiredBy(1000, S, I, C, 500, 5), 0);
    }

    function test_required_fullTargetAfterMaturityPlusGrace() public view {
        assertEq(h.requiredBy(1000, S, I, C, 10, 1400 + 10), 1000);
        assertEq(h.requiredBy(1000, S, I, C, 10, 1_000_000), 1000);
    }

    function testFuzz_required_neverExceedsTargetAndNeverDecreases(uint256 t, uint32 g, uint256 target) public view {
        target = bound(target, 1, 1e30);
        g = uint32(bound(g, 0, I));
        t = bound(t, 0, 1_000_000);
        uint256 r = h.requiredBy(target, S, I, C, g, t);
        assertLe(r, target);
        assertLe(h.requiredBy(target, S, I, C, g, t), h.requiredBy(target, S, I, C, g, t + 1));
    }
}

/// @notice planStatus and expectedByNow through the real vault.
///         Default program: starts at T0+14d, 12 x 30d installments, 3d grace.
///         A 1,200 USDC target means 100 USDC per installment.
contract SavingsVaultScheduleTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;
    uint256 internal constant DAY = 1 days;

    function _status(uint256 planId) internal view returns (ISavingsVault.PlanStatus) {
        return vault.planStatus(planId);
    }

    function test_status_notStartedBeforeStart() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_startTime() - 1);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.NotStarted));
    }

    function test_status_onTrackAtStartAndInsideGrace() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_startTime());
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.OnTrack));
        _warpTo(_startTime() + 3 * DAY - 1);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.OnTrack));
    }

    function test_status_lateOneSecondAfterGraceIfNothingPaid() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_startTime() + 3 * DAY);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.Late));
    }

    function test_status_payingInstallmentFixesLate() public {
        uint256 planId = _openPlan(alice, TARGET);
        _warpTo(_startTime() + 3 * DAY);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.Late));
        _deposit(alice, planId, 100 * USDC);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.OnTrack));
    }

    function test_status_secondInstallmentBecomesRequiredAfterItsGrace() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, 100 * USDC);

        _warpTo(_startTime() + 30 * DAY + 3 * DAY - 1);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.OnTrack));

        _warpTo(_startTime() + 30 * DAY + 3 * DAY);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.Late));
    }

    function test_status_fundedBeforeStartIsFunded() public {
        uint256 planId = _openAndFund(alice, TARGET);
        assertLt(block.timestamp, _startTime());
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.Funded));
    }

    function test_status_underfundedAfterMaturityIsLate() public {
        uint256 planId = _openPlan(alice, TARGET);
        _deposit(alice, planId, TARGET - 1);
        _warpTo(_maturity() + 100 * DAY);
        assertEq(uint8(_status(planId)), uint8(ISavingsVault.PlanStatus.Late));
    }

    function test_status_exitedAndClosed() public {
        uint256 exitedPlan = _openAndFund(alice, TARGET);
        uint256 closedPlan = _openAndFund(bob, TARGET);

        _exit(alice, exitedPlan);
        assertEq(uint8(_status(exitedPlan)), uint8(ISavingsVault.PlanStatus.Exited));

        _warpTo(_maturity());
        _withdraw(bob, closedPlan);
        assertEq(uint8(_status(closedPlan)), uint8(ISavingsVault.PlanStatus.Closed));
    }

    function test_status_revertsForUnknownPlan() public {
        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vault.planStatus(1);
    }

    function test_expectedByNow_followsTheSchedule() public {
        uint256 planId = _openPlan(alice, TARGET);

        assertEq(vault.expectedByNow(planId), 0); // before start

        _warpTo(_startTime());
        assertEq(vault.expectedByNow(planId), 100 * USDC);

        _warpTo(_startTime() + 30 * DAY - 1);
        assertEq(vault.expectedByNow(planId), 100 * USDC);

        _warpTo(_startTime() + 30 * DAY);
        assertEq(vault.expectedByNow(planId), 200 * USDC);

        _warpTo(_maturity() + 365 * DAY);
        assertEq(vault.expectedByNow(planId), TARGET);
    }
}
