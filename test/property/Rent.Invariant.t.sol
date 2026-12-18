// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {PropertyBase} from "./PropertyBase.t.sol";
import {PropertyShares} from "../../src/property/PropertyShares.sol";
import {MockUSDC} from "../mocks/MockUSDC.sol";

contract RentHandler is Test {
    PropertyShares public shares;
    MockUSDC public usdc;
    address public manager;
    address[] public holders;

    uint256 public ghostNetDeposited;
    uint256 public ghostClaimed;

    constructor(PropertyShares s, MockUSDC u, address m, address[] memory h) {
        shares = s;
        usdc = u;
        manager = m;
        for (uint256 i = 0; i < h.length; i++) {
            holders.push(h[i]);
        }
    }

    function holderCount() external view returns (uint256) {
        return holders.length;
    }

    function depositRent(uint256 gross, uint256 expenses) external {
        gross = bound(gross, 1, 100_000e6);
        expenses = bound(expenses, 0, gross);
        vm.startPrank(manager);
        usdc.approve(address(shares), gross);
        shares.depositRent(gross, expenses, bytes32(0));
        vm.stopPrank();
        ghostNetDeposited += gross - expenses;
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = holders[fromSeed % holders.length];
        address to = holders[toSeed % holders.length];
        uint256 bal = shares.balanceOf(from);
        if (bal == 0) return;
        amount = bound(amount, 1, bal);
        vm.prank(from);
        shares.transfer(to, amount);
    }

    function claim(uint256 seed) external {
        address h = holders[seed % holders.length];
        if (shares.pendingRentOf(h) == 0) return;
        vm.prank(h);
        ghostClaimed += shares.claimRent();
    }
}

contract RentInvariantTest is PropertyBase {
    RentHandler internal handler;
    PropertyShares internal shares;
    uint256 internal supplyAtStart;

    function setUp() public override {
        super.setUp();
        uint256 id;
        (id, shares) = _createProperty();
        _buy(bob, id, 500);
        _buy(carol, id, 300);
        _buy(dave, id, 200);
        _close(id);
        supplyAtStart = shares.totalSupply();

        address[] memory h = new address[](3);
        h[0] = bob;
        h[1] = carol;
        h[2] = dave;
        handler = new RentHandler(shares, usdc, manager, h);
        targetContract(address(handler));

        bytes4[] memory sel = new bytes4[](3);
        sel[0] = RentHandler.depositRent.selector;
        sel[1] = RentHandler.transfer.selector;
        sel[2] = RentHandler.claim.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: sel}));
    }

    /// 1. claimable + claimed never exceeds net rent deposited.
    function invariant_neverOverpaysRent() public view {
        uint256 claimable = shares.pendingRentOf(bob) + shares.pendingRentOf(carol) + shares.pendingRentOf(dave);
        assertLe(claimable + handler.ghostClaimed(), handler.ghostNetDeposited());
        assertGe(usdc.balanceOf(address(shares)), claimable);
    }

    /// 2. ShareSale never holds payment tokens.
    function invariant_saleHoldsNoMoney() public view {
        assertEq(usdc.balanceOf(address(sale)), 0);
    }

    /// 3. Supply never increases after creation.
    function invariant_supplyNeverIncreases() public view {
        assertLe(shares.totalSupply(), supplyAtStart);
    }

    /// 4. Shares only sit with approved wallets (the sale contract holds none after close).
    function invariant_sharesOnlyWithApprovedHolders() public view {
        assertEq(shares.balanceOf(bob) + shares.balanceOf(carol) + shares.balanceOf(dave), shares.totalSupply());
    }
}
