// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IComplianceRegistry} from "../interfaces/IComplianceRegistry.sol";
import {PropertyNFT} from "./PropertyNFT.sol";
import {PropertyShares} from "./PropertyShares.sol";
import {ShareSale} from "./ShareSale.sol";

/// @title PropertyFactory
/// @notice One call wires a property: NFT record + share token + sale offering, always the same way.
contract PropertyFactory is Ownable2Step {
    uint256 public constant MAX_SHARES = 1_000_000;

    PropertyNFT public immutable nft;
    ShareSale public immutable sale;
    IComplianceRegistry public immutable registry;

    mapping(address issuer => bool) public isIssuer;

    struct CreatePropertyParams {
        // record
        string metadataURI;
        bytes32 documentHash;
        uint256 valuationAmount;
        bytes32 valuationReportHash;
        // share token
        string shareName;
        string shareSymbol;
        uint256 totalShares;
        // sale
        uint256 pricePerShare;
        IERC20 paymentToken;
        address treasury;
        address manager; // may deposit rent, receives expenses
        uint64 saleStart;
        uint64 saleEnd;
        uint256 minPurchase;
        uint256 maxPerWallet;
    }

    event IssuerSet(address indexed issuer, bool allowed);
    event PropertyCreated(
        uint256 indexed tokenId, address indexed shares, address indexed issuer, address sale, uint256 totalShares
    );

    error NotIssuer();
    error InvalidParams();
    error ZeroAddress();

    constructor(address initialOwner, PropertyNFT nft_, ShareSale sale_, IComplianceRegistry registry_)
        Ownable(initialOwner)
    {
        if (address(nft_) == address(0) || address(sale_) == address(0) || address(registry_) == address(0)) {
            revert ZeroAddress();
        }
        nft = nft_;
        sale = sale_;
        registry = registry_;
    }

    function setIssuer(address issuer, bool allowed) external onlyOwner {
        if (issuer == address(0)) revert ZeroAddress();
        isIssuer[issuer] = allowed;
        emit IssuerSet(issuer, allowed);
    }

    function createProperty(CreatePropertyParams calldata p)
        external
        returns (uint256 tokenId, address sharesAddress)
    {
        if (!isIssuer[msg.sender]) revert NotIssuer();

        if (
            p.totalShares == 0 || p.totalShares > MAX_SHARES || p.pricePerShare == 0
                || p.pricePerShare > type(uint256).max / p.totalShares // price * shares must not overflow
                || p.treasury == address(0) || p.manager == address(0) || address(p.paymentToken) == address(0)
        ) revert InvalidParams();

        // 1. the property record (NFT stays with the issuer)
        tokenId = nft.mintProperty(msg.sender, p.documentHash, p.metadataURI, p.valuationAmount, p.valuationReportHash);

        // 2. the share token: the full supply is minted to the sale contract
        PropertyShares shares = new PropertyShares(
            p.shareName, p.shareSymbol, p.totalShares, registry, p.paymentToken, p.manager, address(sale), owner()
        );
        sharesAddress = address(shares);

        // 3. the offering
        sale.createOffering(
            tokenId,
            ShareSale.NewOffering({
                shares: IERC20(sharesAddress),
                paymentToken: p.paymentToken,
                pricePerShare: p.pricePerShare,
                treasury: p.treasury,
                startTime: p.saleStart,
                endTime: p.saleEnd,
                minPurchase: p.minPurchase,
                maxPerWallet: p.maxPerWallet,
                issuer: msg.sender
            })
        );

        // 4. link the share token on the record
        nft.setSharesToken(tokenId, sharesAddress);

        emit PropertyCreated(tokenId, sharesAddress, msg.sender, address(sale), p.totalShares);
    }
}
