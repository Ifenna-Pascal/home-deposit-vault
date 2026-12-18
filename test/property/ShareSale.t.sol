// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PropertyBase} from "./PropertyBase.t.sol";
import {PropertyShares} from "../../src/property/PropertyShares.sol";
import {PropertyFactory} from "../../src/property/PropertyFactory.sol";
import {ShareSale} from "../../src/property/ShareSale.sol";

contract ShareSaleTest is PropertyBase {
    uint256 internal tokenId;
    PropertyShares internal shares;

    function setUp() public override {
        super.setUp();
        (tokenId, shares) = _createProperty();
    }

    function test_buy_paymentGoesStraightToTreasury() public {
        _buy(bob, tokenId, 10);
        assertEq(shares.balanceOf(bob), 10);
        assertEq(usdc.balanceOf(treasury), 10 * PRICE);
        assertEq(usdc.balanceOf(address(sale)), 0); // never holds money
        (,,,, uint256 remaining,,,,,,) = sale.offerings(tokenId);
        assertEq(remaining, TOTAL_SHARES - 10);
        assertEq(sale.purchased(tokenId, bob), 10);
    }

    function test_buy_emitsEvent() public {
        vm.expectEmit(true, true, true, true, address(sale));
        emit ShareSale.Purchased(tokenId, bob, bob, 10, 10 * PRICE);
        _buy(bob, tokenId, 10);
    }

    function test_buy_unapprovedBuyerReverts() public {
        vm.expectRevert(ShareSale.BuyerNotApproved.selector);
        vm.prank(outsider);
        sale.buy(tokenId, 1, type(uint256).max);
    }

    function test_buy_slippageGuard() public {
        vm.expectRevert(ShareSale.SlippageExceeded.selector);
        vm.prank(bob);
        sale.buy(tokenId, 10, 10 * PRICE - 1);
        vm.prank(bob);
        sale.buy(tokenId, 10, 10 * PRICE); // exact is fine
    }

    function test_buy_zeroAndOverBuyingAndSoldOut() public {
        vm.startPrank(bob);
        vm.expectRevert(ShareSale.ZeroShares.selector);
        sale.buy(tokenId, 0, type(uint256).max);
        vm.expectRevert(ShareSale.ExceedsRemaining.selector);
        sale.buy(tokenId, TOTAL_SHARES + 1, type(uint256).max);
        sale.buy(tokenId, TOTAL_SHARES, type(uint256).max);
        vm.expectRevert(ShareSale.ExceedsRemaining.selector);
        sale.buy(tokenId, 1, type(uint256).max);
        vm.stopPrank();
    }

    function test_buy_minPurchaseAndWalletCap() public {
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.minPurchase = 5;
        p.maxPerWallet = 20;
        (uint256 id,) = _createProperty(p);

        vm.startPrank(bob);
        vm.expectRevert(ShareSale.BelowMinPurchase.selector);
        sale.buy(id, 4, type(uint256).max);
        sale.buy(id, 15, type(uint256).max);
        vm.expectRevert(ShareSale.ExceedsWalletCap.selector);
        sale.buy(id, 6, type(uint256).max);
        sale.buy(id, 5, type(uint256).max); // exactly at the cap
        vm.stopPrank();
    }

    function test_buy_windowEdges() public {
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.saleStart = uint64(block.timestamp + 1 days);
        p.saleEnd = uint64(block.timestamp + 2 days);
        (uint256 id,) = _createProperty(p);

        vm.expectRevert(ShareSale.OutsideSaleWindow.selector);
        _buy(bob, id, 1);

        vm.warp(p.saleStart);
        _buy(bob, id, 1); // first second
        vm.warp(p.saleEnd);
        _buy(bob, id, 1); // last second
        vm.warp(p.saleEnd + 1);
        vm.expectRevert(ShareSale.OutsideSaleWindow.selector);
        _buy(bob, id, 1);
    }

    function test_buy_unknownOfferingReverts() public {
        vm.expectRevert(ShareSale.OfferingNotFound.selector);
        _buy(bob, 99, 1);
    }

    function test_close_issuerAnytimeOthersOnlyAfterEnd() public {
        vm.expectRevert(ShareSale.NotIssuerOrNotEnded.selector);
        vm.prank(bob);
        sale.closeOffering(tokenId);

        vm.warp(block.timestamp + 31 days);
        vm.prank(bob);
        sale.closeOffering(tokenId);
        assertTrue(shares.offeringClosed());
    }

    function test_close_thenBuyingAndReclosingRevert() public {
        _close(tokenId);
        vm.expectRevert(ShareSale.OfferingNotOpen.selector);
        _buy(bob, tokenId, 1);
        vm.expectRevert(ShareSale.OfferingNotOpen.selector);
        _close(tokenId);
    }

    function test_purchaseFor_onlyApprovedVault() public {
        vm.expectRevert(ShareSale.NotApprovedVault.selector);
        vm.prank(bob);
        sale.purchaseFor(tokenId, bob, 1, type(uint256).max);
    }

    function test_purchaseFor_payerPaysBeneficiaryGetsShares() public {
        address vaultLike = makeAddr("vault");
        usdc.mint(vaultLike, 1_000 * USDC);
        vm.prank(vaultLike);
        usdc.approve(address(sale), type(uint256).max);
        vm.prank(admin);
        sale.setApprovedVault(vaultLike, true);

        vm.prank(vaultLike);
        uint256 cost = sale.purchaseFor(tokenId, bob, 3, type(uint256).max);
        assertEq(cost, 3 * PRICE);
        assertEq(shares.balanceOf(bob), 3);
        assertEq(usdc.balanceOf(vaultLike), 1_000 * USDC - cost);
        assertEq(usdc.balanceOf(treasury), cost);
    }

    function test_purchaseFor_beneficiaryMustBeApproved() public {
        address vaultLike = makeAddr("vault");
        vm.prank(admin);
        sale.setApprovedVault(vaultLike, true);
        vm.expectRevert(ShareSale.BuyerNotApproved.selector);
        vm.prank(vaultLike);
        sale.purchaseFor(tokenId, outsider, 1, type(uint256).max);
    }

    function test_adminFunctions() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        vm.prank(bob);
        sale.setApprovedVault(bob, true);

        vm.expectRevert(ShareSale.NotFactory.selector);
        vm.prank(issuer);
        sale.createOffering(
            50,
            ShareSale.NewOffering(shares, usdc, 1, treasury, uint64(block.timestamp), uint64(block.timestamp + 1), 1, 0, issuer)
        );
    }

    function test_quote() public view {
        assertEq(sale.quote(tokenId, 7), 7 * PRICE);
    }
}
