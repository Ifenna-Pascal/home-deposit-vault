// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title ScheduleLib
/// @notice Pure installment-schedule math, kept separate so it can be unit tested in isolation.
library ScheduleLib {
    /// @notice How many installments are due at time `t`.
    /// @dev 0 before `startTime`; otherwise min(count, floor((t - start) / interval) + 1).
    function installmentsDue(uint64 startTime, uint32 interval, uint16 count, uint256 t)
        internal
        pure
        returns (uint256)
    {
        if (t < startTime) return 0;
        uint256 due = (t - startTime) / interval + 1;
        return due > count ? count : due;
    }

    /// @notice Amount that should be saved by `t`, with no grace period (rounds down).
    function expectedBy(uint256 target, uint64 startTime, uint32 interval, uint16 count, uint256 t)
        internal
        pure
        returns (uint256)
    {
        return (target * installmentsDue(startTime, interval, count, t)) / count;
    }

    /// @notice Amount a plan must have saved to count as "on track" at `t`, allowing `grace` seconds.
    /// @dev Uses `t - grace` (floored at 0), so a payment is only "late" once its grace has passed.
    function requiredBy(uint256 target, uint64 startTime, uint32 interval, uint16 count, uint32 grace, uint256 t)
        internal
        pure
        returns (uint256)
    {
        uint256 effective = t >= grace ? t - grace : 0;
        return expectedBy(target, startTime, interval, count, effective);
    }
}
