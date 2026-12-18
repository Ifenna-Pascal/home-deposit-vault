// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PropertyBase} from "./PropertyBase.t.sol";
import {PropertyShares} from "../../src/property/PropertyShares.sol";
import {PropertyFactory} from "../../src/property/PropertyFactory.sol";

/// @notice Transfer rules and rent maths for the share token.
contract PropertySharesTest is PropertyBase {
    uint256 internal tokenId;
    PropertyShares internal shares;

    function setUp() public override {
        super.setUp();
        (tokenId, shares) = _soldOutProperty(); // bob 600, carol 400, offering closed
    }

    function _transfer(address from, address to, uint256 amount) internal {
        vm.prank(from);
        shares.transfer(to, amount);
    }

    /*//////////////////////////////////////////////////////////////
                                 basics
    //////////////////////////////////////////////////////////////*/

    function test_basics() public view {
        assertEq(shares.decimals(), 0);
        assertEq(shares.totalSupply(), TOTAL_SHARES);
        assertEq(shares.balanceOf(bob), 600);
        assertEq(shares.balanceOf(carol), 400);
        assertEq(shares.balanceOf(address(sale)), 0);
        assertEq(shares.name(), "Lekki Apartment 1");
        assertEq(shares.symbol(), "LEK1");
        assertEq(shares.owner(), admin);
        assertEq(shares.manager(), manager);
        assertEq(address(shares.paymentToken()), address(usdc));
        assertTrue(shares.offeringClosed());
    }

    /*//////////////////////////////////////////////////////////////
                             transfer rules
    //////////////////////////////////////////////////////////////*/

    function test_transfer_toApprovedWorks() public {
        _transfer(bob, dave, 100);
        assertEq(shares.balanceOf(bob), 500);
        assertEq(shares.balanceOf(dave), 100);
    }

    function test_transfer_toUnapprovedReverts() public {
        vm.expectRevert(PropertyShares.RecipientNotApproved.selector);
        vm.prank(bob);
        shares.transfer(outsider, 1);
    }

    function test_transfer_toExpiredApprovalReverts() public {
        vm.warp(approvalEnd); // everyone's approval has now expired
        vm.expectRevert(PropertyShares.RecipientNotApproved.selector);
        vm.prank(bob);
        shares.transfer(carol, 1);
    }

    function test_transfer_toFrozenRecipientReverts() public {
        vm.prank(verifier);
        registry.setFrozen(dave, true);
        vm.expectRevert(PropertyShares.RecipientNotApproved.selector);
        vm.prank(bob);
        shares.transfer(dave, 1);
    }

    function test_transfer_fromFrozenSenderReverts() public {
        vm.prank(verifier);
        registry.setFrozen(bob, true);
        vm.expectRevert(PropertyShares.SenderFrozen.selector);
        vm.prank(bob);
        shares.transfer(carol, 1);
    }

    function test_transfer_senderWithExpiredApprovalCanStillSell() public {
        // dave is approved for a short time only.
        vm.prank(verifier);
        registry.setApproved(dave, uint64(block.timestamp + 10 days));
        _transfer(bob, dave, 50);

        vm.warp(block.timestamp + 11 days); // dave's approval expired; carol's is still valid
        assertFalse(registry.isApproved(dave));
        _transfer(dave, carol, 50); // allowed: only the RECIPIENT must be approved
        assertEq(shares.balanceOf(dave), 0);
    }

    function test_transferFrom_followsTheSameRules() public {
        vm.prank(bob);
        shares.approve(dave, 100);

        vm.expectRevert(PropertyShares.RecipientNotApproved.selector);
        vm.prank(dave);
        shares.transferFrom(bob, outsider, 10);

        vm.prank(dave);
        shares.transferFrom(bob, carol, 10);
        assertEq(shares.balanceOf(carol), 410);
    }

    function test_transfer_toTheSaleContractIsExemptFromApproval() public {
        // The sale contract is not on the approved list but may hold shares.
        assertFalse(registry.isApproved(address(sale)));
        _transfer(bob, address(sale), 1);
        assertEq(shares.balanceOf(address(sale)), 1);
    }

    function test_totalSupplyNeverChangesOnTransfer() public {
        _transfer(bob, dave, 100);
        _transfer(carol, dave, 100);
        assertEq(shares.totalSupply(), TOTAL_SHARES);
    }

    /*//////////////////////////////////////////////////////////////
                                  pause
    //////////////////////////////////////////////////////////////*/

    function test_pause_blocksTransfers() public {
        vm.prank(admin);
        shares.pause();
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vm.prank(bob);
        shares.transfer(carol, 1);

        vm.prank(admin);
        shares.unpause();
        _transfer(bob, carol, 1);
    }

    function test_pause_neverBlocksRentClaims() public {
        _depositRent(shares, 1_000 * USDC, 0);
        vm.prank(admin);
        shares.pause();
        assertEq(_claim(bob, shares), 600 * USDC);
    }

    function test_pause_onlyOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        vm.prank(bob);
        shares.pause();
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        vm.prank(bob);
        shares.unpause();
    }

    /*//////////////////////////////////////////////////////////////
                           mint / burn rules
    //////////////////////////////////////////////////////////////*/

    function test_closeOffering_onlySaleContract() public {
        vm.expectRevert(PropertyShares.NotSaleContract.selector);
        vm.prank(issuer);
        shares.closeOffering();
        vm.expectRevert(PropertyShares.NotSaleContract.selector);
        vm.prank(admin);
        shares.closeOffering();
    }

    function test_closeOffering_cannotRunTwice() public {
        vm.prank(address(sale));
        vm.expectRevert(PropertyShares.OfferingAlreadyClosed.selector);
        shares.closeOffering();
    }

    function test_unsoldSharesAreBurnedOnClose() public {
        (uint256 id2, PropertyShares s2) = _createProperty();
        _buy(bob, id2, 250);
        assertEq(s2.totalSupply(), TOTAL_SHARES);
        _close(id2);
        assertEq(s2.totalSupply(), 250); // 750 unsold shares burned
        assertEq(s2.balanceOf(address(sale)), 0);
    }

    function test_noOneCanBurnTheirOwnShares() public {
        // There is no burn function; the only burn path is closeOffering by the sale contract.
        (bool ok,) = address(shares).call(abi.encodeWithSignature("burn(uint256)", 1));
        assertFalse(ok);
    }

    /*//////////////////////////////////////////////////////////////
                              forceTransfer
    //////////////////////////////////////////////////////////////*/

    function test_forceTransfer_movesSharesAndEmits() public {
        vm.expectEmit(true, true, false, true, address(shares));
        emit PropertyShares.ForceTransferred(bob, dave, 100, bytes32("court-order"));
        vm.prank(admin);
        shares.forceTransfer(bob, dave, 100, bytes32("court-order"));
        assertEq(shares.balanceOf(bob), 500);
        assertEq(shares.balanceOf(dave), 100);
    }

    function test_forceTransfer_onlyOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, issuer));
        vm.prank(issuer);
        shares.forceTransfer(bob, dave, 1, bytes32(0));
    }

    function test_forceTransfer_recipientMustBeApproved() public {
        vm.expectRevert(PropertyShares.RecipientNotApproved.selector);
        vm.prank(admin);
        shares.forceTransfer(bob, outsider, 1, bytes32(0));
    }

    function test_forceTransfer_worksFromFrozenWalletAndWhilePaused() public {
        vm.prank(verifier);
        registry.setFrozen(bob, true);
        vm.prank(admin);
        shares.pause();

        vm.prank(admin);
        shares.forceTransfer(bob, dave, 600, bytes32("lost-wallet"));
        assertEq(shares.balanceOf(dave), 600);

        // The bypass is switched off again afterwards: a normal transfer is still blocked.
        vm.expectRevert(Pausable.EnforcedPause.selector);
        vm.prank(carol);
        shares.transfer(dave, 1);
    }

    function test_forceTransfer_settlesRentForBothSides() public {
        _depositRent(shares, 1_000 * USDC, 0); // bob 600, carol 400
        vm.prank(admin);
        shares.forceTransfer(bob, dave, 600, bytes32(0));

        // Bob keeps the rent earned while he held the shares; dave starts from zero.
        assertEq(shares.pendingRentOf(bob), 600 * USDC);
        assertEq(shares.pendingRentOf(dave), 0);
    }

    function test_forceTransfer_cannotPullFromSaleContractOrToZero() public {
        vm.startPrank(admin);
        vm.expectRevert(PropertyShares.CannotForceFromSaleContract.selector);
        shares.forceTransfer(address(sale), dave, 1, bytes32(0));
        vm.expectRevert(PropertyShares.ZeroAddress.selector);
        shares.forceTransfer(bob, address(0), 1, bytes32(0));
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                           rent: deposit rules
    //////////////////////////////////////////////////////////////*/

    function test_depositRent_beforeOfferingClosesReverts() public {
        (uint256 id2, PropertyShares s2) = _createProperty();
        _buy(bob, id2, 10);
        vm.startPrank(manager);
        usdc.approve(address(s2), 100 * USDC);
        vm.expectRevert(PropertyShares.OfferingNotClosed.selector);
        s2.depositRent(100 * USDC, 0, bytes32(0));
        vm.stopPrank();
    }

    function test_depositRent_onlyManager() public {
        vm.expectRevert(PropertyShares.NotManager.selector);
        vm.prank(issuer);
        shares.depositRent(1, 0, bytes32(0));
    }

    function test_depositRent_zeroGrossReverts() public {
        vm.expectRevert(PropertyShares.ZeroAmount.selector);
        vm.prank(manager);
        shares.depositRent(0, 0, bytes32(0));
    }

    function test_depositRent_expensesAboveGrossReverts() public {
        vm.expectRevert(PropertyShares.ExpensesExceedGross.selector);
        vm.prank(manager);
        shares.depositRent(100, 101, bytes32(0));
    }

    function test_depositRent_noSharesOutstandingReverts() public {
        (uint256 id2, PropertyShares s2) = _createProperty();
        _close(id2); // nobody bought: everything burned, supply is 0
        assertEq(s2.totalSupply(), 0);
        vm.startPrank(manager);
        usdc.approve(address(s2), 100);
        vm.expectRevert(PropertyShares.ZeroAmount.selector);
        s2.depositRent(100, 0, bytes32(0));
        vm.stopPrank();
    }

    function test_depositRent_paysExpensesToManagerAndHoldsTheNet() public {
        uint256 managerBefore = usdc.balanceOf(manager);
        _depositRent(shares, 1_000 * USDC, 100 * USDC);

        // The manager paid 1,000 in and got 100 of expenses straight back.
        assertEq(usdc.balanceOf(manager), managerBefore - 900 * USDC);
        assertEq(usdc.balanceOf(address(shares)), 900 * USDC);
    }

    function test_depositRent_recordsHistory() public {
        _depositRent(shares, 1_000 * USDC, 100 * USDC);
        _depositRent(shares, 500 * USDC, 0);

        assertEq(shares.rentHistoryCount(), 2);
        PropertyShares.RentDeposit memory r0 = shares.rentAt(0);
        assertEq(r0.gross, 1_000 * USDC);
        assertEq(r0.expenses, 100 * USDC);
        assertEq(r0.net, 900 * USDC);
        assertEq(r0.memoHash, bytes32("memo"));
        assertEq(shares.rentAt(1).net, 500 * USDC);
    }

    /*//////////////////////////////////////////////////////////////
                             rent: payouts
    //////////////////////////////////////////////////////////////*/

    function test_rent_twoHoldersSplitByShares() public {
        _depositRent(shares, 1_000 * USDC, 100 * USDC); // net 900: bob 60% = 540, carol 40% = 360

        assertEq(shares.pendingRentOf(bob), 540 * USDC);
        assertEq(shares.pendingRentOf(carol), 360 * USDC);

        assertEq(_claim(bob, shares), 540 * USDC);
        assertEq(_claim(carol, shares), 360 * USDC);
        assertEq(usdc.balanceOf(address(shares)), 0);
    }

    function test_rent_singleHolderGetsEverything() public {
        (uint256 id2, PropertyShares s2) = _createProperty();
        _buy(bob, id2, 5);
        _close(id2); // only 5 shares exist, all bob's
        _depositRent(s2, 700 * USDC, 0);
        assertEq(_claim(bob, s2), 700 * USDC);
    }

    function test_rent_claimTwiceReverts() public {
        _depositRent(shares, 1_000 * USDC, 0);
        _claim(bob, shares);
        vm.expectRevert(PropertyShares.NothingToClaim.selector);
        vm.prank(bob);
        shares.claimRent();
    }

    function test_rent_nonHolderHasNothingToClaim() public {
        _depositRent(shares, 1_000 * USDC, 0);
        vm.expectRevert(PropertyShares.NothingToClaim.selector);
        vm.prank(outsider);
        shares.claimRent();
    }

    function test_rent_emitsClaimEvent() public {
        _depositRent(shares, 1_000 * USDC, 0);
        vm.expectEmit(true, false, false, true, address(shares));
        emit PropertyShares.RentClaimed(bob, 600 * USDC);
        _claim(bob, shares);
    }

    function test_rent_transferBetweenDepositsSplitsByHoldingPeriod() public {
        _depositRent(shares, 1_000 * USDC, 0); // bob 600, carol 400
        _transfer(bob, carol, 100); // bob 500, carol 500
        _depositRent(shares, 1_000 * USDC, 0); // bob 500, carol 500

        // bob: 600 (first period) + 500 (second) ; carol: 400 + 500
        assertEq(shares.pendingRentOf(bob), 1_100 * USDC);
        assertEq(shares.pendingRentOf(carol), 900 * USDC);
        assertEq(_claim(bob, shares), 1_100 * USDC);
        assertEq(_claim(carol, shares), 900 * USDC);
    }

    function test_rent_newHolderGetsNothingFromEarlierDeposits() public {
        _depositRent(shares, 1_000 * USDC, 0);
        _transfer(bob, dave, 600); // dave arrives AFTER the deposit
        assertEq(shares.pendingRentOf(dave), 0);
        assertEq(shares.pendingRentOf(bob), 600 * USDC); // bob keeps what he earned

        _depositRent(shares, 1_000 * USDC, 0);
        assertEq(shares.pendingRentOf(dave), 600 * USDC);
        assertEq(shares.pendingRentOf(bob), 600 * USDC);
    }

    function test_rent_claimBetweenDepositsDoesNotDoublePay() public {
        _depositRent(shares, 1_000 * USDC, 0);
        _claim(bob, shares);
        _depositRent(shares, 1_000 * USDC, 0);
        assertEq(_claim(bob, shares), 600 * USDC);
        assertEq(usdc.balanceOf(bob), 1_000_000 * USDC - 60_000 * USDC + 1_200 * USDC);
    }

    function test_rent_pendingViewMatchesActualClaim() public {
        _depositRent(shares, 777 * USDC, 7 * USDC);
        _transfer(bob, dave, 123);
        _depositRent(shares, 333 * USDC, 0);

        uint256 expected = shares.pendingRentOf(bob);
        assertEq(_claim(bob, shares), expected);
        assertEq(shares.pendingRentOf(bob), 0);
    }

    function test_rent_expiredApprovalDoesNotStopClaiming() public {
        _depositRent(shares, 1_000 * USDC, 0);
        vm.warp(approvalEnd + 1);
        assertFalse(registry.isApproved(bob));
        assertEq(_claim(bob, shares), 600 * USDC);
    }

    /*//////////////////////////////////////////////////////////////
                             rent: rounding
    //////////////////////////////////////////////////////////////*/

    /// @dev 3 shares, 3 holders, 100 units of rent each time: 100 / 3 does not divide evenly.
    function _threeShareProperty() internal returns (PropertyShares s3) {
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.totalShares = 3;
        p.pricePerShare = 1 * USDC;
        uint256 id;
        (id, s3) = _createProperty(p);
        _buy(bob, id, 1);
        _buy(carol, id, 1);
        _buy(dave, id, 1);
        _close(id);
    }

    function test_rounding_neverOverpaysAndCarryRecoversDust() public {
        PropertyShares s3 = _threeShareProperty();

        // First deposit: 100 units / 3 holders = 33 each, 1 unit is dust (not yet allocated).
        _depositRent(s3, 100, 0);
        assertEq(s3.pendingRentOf(bob), 33);
        assertEq(s3.pendingRentOf(carol), 33);
        assertEq(s3.pendingRentOf(dave), 33);
        assertLe(s3.pendingRentOf(bob) * 3, 100);

        // The remainder is carried forward: after 3 deposits of 100 (300 total), each gets exactly 100.
        _depositRent(s3, 100, 0);
        _depositRent(s3, 100, 0);
        assertEq(s3.pendingRentOf(bob), 100);
        assertEq(s3.pendingRentOf(carol), 100);
        assertEq(s3.pendingRentOf(dave), 100);

        _claim(bob, s3);
        _claim(carol, s3);
        _claim(dave, s3);
        assertEq(usdc.balanceOf(address(s3)), 0);
    }

    function testFuzz_rounding_totalClaimableNeverExceedsDeposited(uint256 a, uint256 b, uint256 c) public {
        a = bound(a, 1, 1_000_000 * USDC);
        b = bound(b, 1, 1_000_000 * USDC);
        c = bound(c, 1, 1_000_000 * USDC);

        _depositRent(shares, a, 0);
        _transfer(bob, dave, 137);
        _depositRent(shares, b, 0);
        _transfer(carol, dave, 59);
        _depositRent(shares, c, 0);

        uint256 totalClaimable =
            shares.pendingRentOf(bob) + shares.pendingRentOf(carol) + shares.pendingRentOf(dave);
        assertLe(totalClaimable, a + b + c);
        assertLe(totalClaimable, usdc.balanceOf(address(shares)));
        // Dust is tiny: less than one smallest unit per holder per deposit.
        assertLe(a + b + c - totalClaimable, 9);
    }
}
