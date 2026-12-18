// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";

/// @title PropertyNFT
/// @notice One token per property. It is the RECORD of the property (document hash, valuation history),
///         NOT the ownership. Ownership is represented by that property's PropertyShares token.
/// @dev Transfers are locked on purpose: the NFT stays with the issuer; only minting is allowed.
contract PropertyNFT is ERC721, Ownable2Step {
    enum PropertyStatus {
        Draft,
        Listed,
        Delisted
    }

    struct PropertyInfo {
        bytes32 documentHash;
        string metadataURI;
        PropertyStatus status;
        address sharesToken;
        uint64 createdAt;
    }

    struct Valuation {
        uint256 amount;
        uint64 date;
        bytes32 reportHash;
    }

    address public factory;
    address public appraiser;
    uint256 public nextTokenId = 1; // ids start at 1

    mapping(uint256 tokenId => PropertyInfo) internal _properties;
    mapping(uint256 tokenId => Valuation[]) internal _valuations;

    event FactorySet(address indexed factory);
    event AppraiserSet(address indexed appraiser);
    event PropertyMinted(uint256 indexed tokenId, address indexed to, bytes32 documentHash, string metadataURI);
    event ValuationAdded(uint256 indexed tokenId, uint256 amount, uint64 date, bytes32 reportHash);
    event SharesTokenSet(uint256 indexed tokenId, address indexed sharesToken);
    event StatusSet(uint256 indexed tokenId, PropertyStatus status);

    error NotFactory();
    error NotAppraiser();
    error TransfersLocked();
    error ZeroAddress();
    error ZeroValuation();
    error PropertyNotFound();
    error SharesTokenAlreadySet();

    modifier onlyFactory() {
        if (msg.sender != factory) revert NotFactory();
        _;
    }

    constructor(address initialOwner) ERC721("Property Record", "PROP") Ownable(initialOwner) {}

    /*//////////////////////////////////////////////////////////////
                                  ROLES
    //////////////////////////////////////////////////////////////*/

    function setFactory(address newFactory) external onlyOwner {
        if (newFactory == address(0)) revert ZeroAddress();
        factory = newFactory;
        emit FactorySet(newFactory);
    }

    function setAppraiser(address newAppraiser) external onlyOwner {
        if (newAppraiser == address(0)) revert ZeroAddress();
        appraiser = newAppraiser;
        emit AppraiserSet(newAppraiser);
    }

    /*//////////////////////////////////////////////////////////////
                                 MINTING
    //////////////////////////////////////////////////////////////*/

    function mintProperty(
        address to,
        bytes32 documentHash,
        string calldata metadataURI,
        uint256 initialValuation,
        bytes32 initialReportHash
    ) external onlyFactory returns (uint256 tokenId) {
        if (to == address(0)) revert ZeroAddress();
        if (initialValuation == 0) revert ZeroValuation();

        tokenId = nextTokenId++;
        PropertyInfo storage info = _properties[tokenId];
        info.documentHash = documentHash;
        info.metadataURI = metadataURI;
        info.status = PropertyStatus.Draft;
        info.createdAt = uint64(block.timestamp);

        _valuations[tokenId].push(Valuation(initialValuation, uint64(block.timestamp), initialReportHash));

        _mint(to, tokenId); // plain _mint: no receiver callback, so no reentrancy surface

        emit PropertyMinted(tokenId, to, documentHash, metadataURI);
        emit ValuationAdded(tokenId, initialValuation, uint64(block.timestamp), initialReportHash);
    }

    /// @notice Links the share token (once) and marks the property Listed.
    function setSharesToken(uint256 tokenId, address token) external onlyFactory {
        PropertyInfo storage info = _getInfo(tokenId);
        if (token == address(0)) revert ZeroAddress();
        if (info.sharesToken != address(0)) revert SharesTokenAlreadySet();
        info.sharesToken = token;
        info.status = PropertyStatus.Listed;
        emit SharesTokenSet(tokenId, token);
        emit StatusSet(tokenId, PropertyStatus.Listed);
    }

    /// @notice Owner can delist a property (emergency). This record change never moves funds or shares.
    function setStatus(uint256 tokenId, PropertyStatus status) external onlyOwner {
        _getInfo(tokenId).status = status;
        emit StatusSet(tokenId, status);
    }

    function addValuation(uint256 tokenId, uint256 amount, bytes32 reportHash) external {
        if (msg.sender != appraiser) revert NotAppraiser();
        _getInfo(tokenId);
        if (amount == 0) revert ZeroValuation();
        _valuations[tokenId].push(Valuation(amount, uint64(block.timestamp), reportHash));
        emit ValuationAdded(tokenId, amount, uint64(block.timestamp), reportHash);
    }

    /*//////////////////////////////////////////////////////////////
                                  VIEWS
    //////////////////////////////////////////////////////////////*/

    function getProperty(uint256 tokenId) external view returns (PropertyInfo memory) {
        return _getInfo(tokenId);
    }

    function latestValuation(uint256 tokenId) external view returns (Valuation memory) {
        _getInfo(tokenId);
        Valuation[] storage v = _valuations[tokenId];
        return v[v.length - 1]; // always at least the initial valuation
    }

    function valuationCount(uint256 tokenId) external view returns (uint256) {
        _getInfo(tokenId);
        return _valuations[tokenId].length;
    }

    function valuationAt(uint256 tokenId, uint256 index) external view returns (Valuation memory) {
        _getInfo(tokenId);
        return _valuations[tokenId][index];
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        return _properties[tokenId].metadataURI;
    }

    /*//////////////////////////////////////////////////////////////
                               INTERNALS
    //////////////////////////////////////////////////////////////*/

    function _getInfo(uint256 tokenId) internal view returns (PropertyInfo storage) {
        if (tokenId == 0 || tokenId >= nextTokenId) revert PropertyNotFound();
        return _properties[tokenId];
    }

    /// @dev Only minting is allowed. Any transfer or burn (token already has an owner) is blocked.
    function _update(address to, uint256 tokenId, address auth) internal override returns (address) {
        if (_ownerOf(tokenId) != address(0)) revert TransfersLocked();
        return super._update(to, tokenId, auth);
    }
}
