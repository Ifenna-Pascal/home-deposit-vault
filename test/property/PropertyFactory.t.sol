// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PropertyBase} from "./PropertyBase.t.sol";
import {PropertyShares} from "../../src/property/PropertyShares.sol";
import {PropertyFactory} from "../../src/property/PropertyFactory.sol";
import {PropertyNFT} from "../../src/property/PropertyNFT.sol";

contract PropertyFactoryTest is PropertyBase {
    function test_createProperty_wiresEverything() public {
        (uint256 id, PropertyShares shares) = _createProperty();

        assertEq(id, 1);
        assertEq(nft.ownerOf(id), issuer);
        PropertyNFT.PropertyInfo memory info = nft.getProperty(id);
        assertEq(info.sharesToken, address(shares));
        assertEq(uint8(info.status), uint8(PropertyNFT.PropertyStatus.Listed));

        assertEq(shares.totalSupply(), TOTAL_SHARES);
        assertEq(shares.balanceOf(address(sale)), TOTAL_SHARES);
        assertEq(shares.saleContract(), address(sale));
        assertEq(shares.manager(), manager);
        assertEq(address(shares.registry()), address(registry));
        assertEq(shares.owner(), admin);

        assertEq(sale.quote(id, 1), PRICE);
    }

    function test_createProperty_onlyIssuer() public {
        PropertyFactory.CreatePropertyParams memory p = _params();
        vm.expectRevert(PropertyFactory.NotIssuer.selector);
        vm.prank(bob);
        factory.createProperty(p);
    }

    function test_createProperty_bounds() public {
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.totalShares = 0;
        _expectInvalid(p);
        p = _params();
        p.totalShares = 1_000_001;
        _expectInvalid(p);
        p = _params();
        p.pricePerShare = 0;
        _expectInvalid(p);
        p = _params();
        p.pricePerShare = type(uint256).max;
        _expectInvalid(p); // price * shares would overflow
        p = _params();
        p.treasury = address(0);
        _expectInvalid(p);
    }

    function _expectInvalid(PropertyFactory.CreatePropertyParams memory p) internal {
        vm.expectRevert(PropertyFactory.InvalidParams.selector);
        vm.prank(issuer);
        factory.createProperty(p);
    }

    function test_createProperty_maxSharesAllowed() public {
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.totalShares = 1_000_000;
        _createProperty(p);
    }

    function test_setIssuer_onlyOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        vm.prank(bob);
        factory.setIssuer(bob, true);

        vm.prank(admin);
        factory.setIssuer(issuer, false);
        PropertyFactory.CreatePropertyParams memory p = _params();
        vm.expectRevert(PropertyFactory.NotIssuer.selector);
        vm.prank(issuer);
        factory.createProperty(p);
    }

    function test_twoPropertiesGetSeparateTokens() public {
        (uint256 id1, PropertyShares s1) = _createProperty();
        (uint256 id2, PropertyShares s2) = _createProperty();
        assertEq(id2, id1 + 1);
        assertTrue(address(s1) != address(s2));
    }

    function test_fullDemoFlow() public {
        // list -> two buyers -> close -> rent -> both claim
        (uint256 id, PropertyShares shares) = _createProperty();
        _buy(bob, id, 300);
        _buy(carol, id, 200);
        _close(id); // 500 unsold burned
        assertEq(shares.totalSupply(), 500);

        _depositRent(shares, 1_100 * USDC, 100 * USDC); // net 1,000
        assertEq(_claim(bob, shares), 600 * USDC);
        assertEq(_claim(carol, shares), 400 * USDC);
        assertEq(usdc.balanceOf(treasury), 500 * PRICE);
        assertEq(usdc.balanceOf(address(sale)), 0);
    }
}
