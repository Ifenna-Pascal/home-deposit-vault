// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultProgramsTest is SavingsVaultBase {
    /*//////////////////////////////////////////////////////////////
                              HELPERS
    //////////////////////////////////////////////////////////////*/

    function _create(ISavingsVault.CreateProgramParams memory p) internal returns (uint256) {
        vm.prank(owner);
        return vault.createProgram(p);
    }

    function _expectInvalid(ISavingsVault.CreateProgramParams memory p) internal {
        vm.expectRevert(ISavingsVault.InvalidProgramParams.selector);
        vm.prank(owner);
        vault.createProgram(p);
    }

    function _notOwnerError(address who) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, who);
    }

    /*//////////////////////////////////////////////////////////////
                           setTokenAllowed
    //////////////////////////////////////////////////////////////*/

    function test_setTokenAllowed_setsFlagAndEmits() public {
        address token = makeAddr("someToken");
        assertFalse(vault.allowedTokens(token));

        vm.expectEmit(true, false, false, true, address(vault));
        emit ISavingsVault.TokenAllowed(token, true);
        vm.prank(owner);
        vault.setTokenAllowed(token, true);

        assertTrue(vault.allowedTokens(token));
    }

    function test_setTokenAllowed_canRemove() public {
        vm.prank(owner);
        vault.setTokenAllowed(address(usdc), false);
        assertFalse(vault.allowedTokens(address(usdc)));
    }

    function test_setTokenAllowed_revertsOnZeroAddress() public {
        vm.expectRevert(ISavingsVault.ZeroAddress.selector);
        vm.prank(owner);
        vault.setTokenAllowed(address(0), true);
    }

    function test_setTokenAllowed_revertsForStranger() public {
        vm.expectRevert(_notOwnerError(alice));
        vm.prank(alice);
        vault.setTokenAllowed(address(usdc), true);
    }

    /*//////////////////////////////////////////////////////////////
                         createProgram: happy path
    //////////////////////////////////////////////////////////////*/

    function test_createProgram_firstIdIsOneAndCounterAdvances() public view {
        assertEq(programId, 1);
        assertEq(vault.nextProgramId(), 2);
    }

    function test_createProgram_secondProgramGetsIdTwo() public {
        assertEq(_create(_defaultParams()), 2);
        assertEq(vault.nextProgramId(), 3);
    }

    function test_createProgram_storesFieldsAndDerivesMaturity() public view {
        ISavingsVault.Program memory prog = vault.getProgram(programId);
        ISavingsVault.CreateProgramParams memory p = _defaultParams();

        assertEq(address(prog.token), address(usdc));
        assertEq(prog.name, p.name);
        assertEq(prog.enrollmentEnd, p.enrollmentEnd);
        assertEq(prog.startTime, p.startTime);
        assertEq(prog.installmentCount, 12);
        assertEq(prog.installmentInterval, 30 days);
        assertEq(prog.graceSeconds, 3 days);
        assertEq(prog.earlyExitFeeBps, 500);
        assertEq(prog.minTarget, 100 * USDC);
        assertEq(prog.maxTarget, 10_000 * USDC);

        // maturity = start + interval * count
        assertEq(prog.maturityTime, p.startTime + 30 days * 12);

        // accounting fields start empty
        assertEq(prog.bonusPool, 0);
        assertEq(prog.fundedPrincipal, 0);
        assertEq(prog.frozenBonus, 0);
        assertEq(prog.frozenFundedPrincipal, 0);
        assertFalse(prog.finalized);
    }

    function test_createProgram_emitsEvent() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        uint64 maturity = p.startTime + uint64(p.installmentInterval) * uint64(p.installmentCount);

        vm.expectEmit(true, true, false, true, address(vault));
        emit ISavingsVault.ProgramCreated(2, address(usdc), p.name, p.startTime, maturity);
        _create(p);
    }

    /*//////////////////////////////////////////////////////////////
                        createProgram: access + token
    //////////////////////////////////////////////////////////////*/

    function test_createProgram_revertsForStranger() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        vm.expectRevert(_notOwnerError(alice));
        vm.prank(alice);
        vault.createProgram(p);
    }

    function test_createProgram_revertsIfTokenNotAllowed() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.token = IERC20(makeAddr("unknownToken"));
        vm.expectRevert(ISavingsVault.TokenNotAllowed.selector);
        vm.prank(owner);
        vault.createProgram(p);
    }

    function test_createProgram_revertsAfterTokenRemoved() public {
        vm.prank(owner);
        vault.setTokenAllowed(address(usdc), false);
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        vm.expectRevert(ISavingsVault.TokenNotAllowed.selector);
        vm.prank(owner);
        vault.createProgram(p);
    }

    /*//////////////////////////////////////////////////////////////
                    createProgram: each bound violated
    //////////////////////////////////////////////////////////////*/

    function test_createProgram_revertsIfEnrollmentEndsAfterStart() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.enrollmentEnd = p.startTime + 1;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfStartIsNotInTheFuture() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.enrollmentEnd = uint64(block.timestamp);
        p.startTime = uint64(block.timestamp); // == now is not allowed (must be > now)
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfCountIsZero() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentCount = 0;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfCountAboveSixty() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentCount = 61;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfIntervalBelowOneDay() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentInterval = 1 days - 1;
        p.graceSeconds = 0;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfIntervalAboveNinetyDays() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentInterval = 90 days + 1;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfGraceLongerThanInterval() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.graceSeconds = p.installmentInterval + 1;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfFeeAboveMax() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.earlyExitFeeBps = 1001;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfMinTargetIsZero() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.minTarget = 0;
        _expectInvalid(p);
    }

    function test_createProgram_revertsIfMinAboveMax() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.minTarget = p.maxTarget + 1;
        _expectInvalid(p);
    }

    /*//////////////////////////////////////////////////////////////
               createProgram: exact boundaries ARE allowed
    //////////////////////////////////////////////////////////////*/

    function test_createProgram_allowsCountOneAndSixty() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentCount = 1;
        uint256 id1 = _create(p);
        p.installmentCount = 60;
        uint256 id60 = _create(p);
        assertEq(vault.getProgram(id1).installmentCount, 1);
        assertEq(vault.getProgram(id60).installmentCount, 60);
    }

    function test_createProgram_allowsIntervalOneDayAndNinetyDays() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.installmentInterval = 1 days;
        p.graceSeconds = 1 days; // grace == interval is allowed
        _create(p);

        p.installmentInterval = 90 days;
        p.graceSeconds = 0;
        uint256 id = _create(p);
        assertEq(vault.getProgram(id).installmentInterval, 90 days);
    }

    function test_createProgram_allowsMaxFeeAndZeroFee() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.earlyExitFeeBps = 1000;
        _create(p);
        p.earlyExitFeeBps = 0;
        _create(p);
    }

    function test_createProgram_allowsEnrollmentEndEqualToStartAndMinEqualMax() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.enrollmentEnd = p.startTime;
        p.minTarget = 500 * USDC;
        p.maxTarget = 500 * USDC;
        _create(p);
    }

    function test_createProgram_allowsStartOneSecondInTheFuture() public {
        ISavingsVault.CreateProgramParams memory p = _defaultParams();
        p.enrollmentEnd = uint64(block.timestamp + 1);
        p.startTime = uint64(block.timestamp + 1);
        _create(p);
    }

    /*//////////////////////////////////////////////////////////////
                              getProgram
    //////////////////////////////////////////////////////////////*/

    function test_getProgram_revertsForIdZero() public {
        vm.expectRevert(ISavingsVault.ProgramNotFound.selector);
        vault.getProgram(0);
    }

    function test_getProgram_revertsForUnknownId() public {
        vm.expectRevert(ISavingsVault.ProgramNotFound.selector);
        vault.getProgram(2);
    }

    /*//////////////////////////////////////////////////////////////
                              pause
    //////////////////////////////////////////////////////////////*/

    function test_pauseDeposits_ownerCanPauseAndUnpause() public {
        assertFalse(vault.paused());
        vm.prank(owner);
        vault.pauseDeposits();
        assertTrue(vault.paused());
        vm.prank(owner);
        vault.unpauseDeposits();
        assertFalse(vault.paused());
    }

    function test_pauseDeposits_revertsForStranger() public {
        vm.expectRevert(_notOwnerError(alice));
        vm.prank(alice);
        vault.pauseDeposits();
    }

    function test_unpauseDeposits_revertsForStranger() public {
        vm.prank(owner);
        vault.pauseDeposits();
        vm.expectRevert(_notOwnerError(alice));
        vm.prank(alice);
        vault.unpauseDeposits();
    }

    function test_unpauseDeposits_revertsIfNotPaused() public {
        vm.expectRevert(Pausable.ExpectedPause.selector);
        vm.prank(owner);
        vault.unpauseDeposits();
    }

    function test_pauseDeposits_revertsIfAlreadyPaused() public {
        vm.startPrank(owner);
        vault.pauseDeposits();
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vault.pauseDeposits();
        vm.stopPrank();
    }
}
