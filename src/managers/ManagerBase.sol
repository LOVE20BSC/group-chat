// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupChat} from "../interfaces/IGroupChat.sol";
import {IManagerBase} from "../interfaces/managers/IManagerBase.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {ILOVE20Token} from "@core/interfaces/ILOVE20Token.sol";
import {IMemberNFT} from "@core/interfaces/IMemberNFT.sol";
import {IMint} from "@core/interfaces/IMint.sol";
import {IPhase} from "@core/interfaces/IPhase.sol";
import {IStake} from "@core/interfaces/IStake.sol";
import {IVote} from "@core/interfaces/IVote.sol";

abstract contract ManagerBase is IManagerBase {
    using SafeERC20 for IERC20;

    address public immutable GROUP_CHAT_ADDRESS;
    address public immutable GROUP_ADDRESS;
    uint256 internal immutable MAX_NAME_LENGTH;
    address public immutable BAN_SOURCE_ADDRESS;
    address public immutable BEFORE_POST_PLUGIN_ADDRESS;
    address public immutable AFTER_POST_PLUGIN_ADDRESS;
    address public immutable STAKE_ADDRESS;
    address public immutable LAUNCH_ADDRESS;
    address public immutable PHASE_ADDRESS;
    address public immutable VOTE_ADDRESS;

    bytes16 internal constant HEX_SYMBOLS = "0123456789abcdef";
    uint256 internal constant GROUP_NAME_RANDOM_HEX_LENGTH = 4;
    uint256 internal constant GROUP_NAME_SEPARATOR_BYTES = 1;

    uint256 internal _mintNonce;

    // forge-lint: disable-next-item(missing-zero-check)
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        address voteAddress
    ) {
        address memberNFT = IGroupChat(groupChatAddress).GROUP_ADDRESS();
        GROUP_CHAT_ADDRESS = groupChatAddress;
        GROUP_ADDRESS = memberNFT;
        MAX_NAME_LENGTH = IMemberNFT(memberNFT).MAX_NAME_LENGTH();
        BAN_SOURCE_ADDRESS = banSourceAddress;
        BEFORE_POST_PLUGIN_ADDRESS = beforePostPluginAddress;
        AFTER_POST_PLUGIN_ADDRESS = afterPostPluginAddress;
        VOTE_ADDRESS = voteAddress;
        STAKE_ADDRESS = IVote(voteAddress).STAKE_ADDRESS();
        LAUNCH_ADDRESS = IStake(STAKE_ADDRESS).LAUNCH_ADDRESS();
        PHASE_ADDRESS = IStake(STAKE_ADDRESS).PHASE_ADDRESS();
    }

    function TYPE_CODE() external view returns (string memory) {
        return _typeCode();
    }

    function currentPhase() public view returns (uint256) {
        return IPhase(PHASE_ADDRESS).currentPhase();
    }

    function onERC721Received(address operator, address from, uint256 tokenId, bytes calldata)
        external
        view
        returns (bytes4)
    {
        if (msg.sender != GROUP_ADDRESS || from != address(0)) {
            revert UnexpectedManagerERC721Received(operator, from, tokenId);
        }
        return IERC721Receiver.onERC721Received.selector;
    }

    function _mintManagedGroup(
        string memory groupNameStem,
        uint256 randomHexLength
    ) internal returns (uint256 groupId) {
        string memory groupName = _nextGroupName(groupNameStem, randomHexLength);
        IMemberNFT memberNFT = IMemberNFT(GROUP_ADDRESS);

        uint256 expectedMintCost = memberNFT.calculateMintCost(groupName);
        if (expectedMintCost != 0) {
            address love20 = memberNFT.LOVE20_TOKEN_ADDRESS();
            IERC20(love20).safeTransferFrom(msg.sender, address(this), expectedMintCost);
            IERC20(love20).forceApprove(GROUP_ADDRESS, expectedMintCost);
        }

        (groupId,) = memberNFT.mint(groupName);
    }

    function _activateManagedGroup(uint256 groupId) internal {
        IGroupChat(GROUP_CHAT_ADDRESS).activateChat(
            groupId, address(this), BAN_SOURCE_ADDRESS, BEFORE_POST_PLUGIN_ADDRESS, AFTER_POST_PLUGIN_ADDRESS
        );
    }

    function _deriveRootVoteAddress(address groupChatAddress) internal view returns (address) {
        address memberNFTAddress = IGroupChat(groupChatAddress).GROUP_ADDRESS();
        address rootTokenAddress = IMemberNFT(memberNFTAddress).LOVE20_TOKEN_ADDRESS();
        address minterAddress = ILOVE20Token(rootTokenAddress).MINTER();
        return IMint(minterAddress).VOTE_ADDRESS();
    }

    function _checkNotManaged(uint256 managedGroupId) internal pure {
        if (managedGroupId != 0) {
            revert AlreadyManaged(managedGroupId);
        }
    }

    function _typeCode() internal view virtual returns (string memory);

    function _managedGroupNameStem(string memory payload)
        internal
        view
        returns (string memory stem, uint256 randomHexLength)
    {
        string memory typeCode = _typeCode();
        uint256 fixedBytes = bytes(typeCode).length + GROUP_NAME_SEPARATOR_BYTES * 2
            + GROUP_NAME_RANDOM_HEX_LENGTH;

        if (bytes(payload).length != 0 && fixedBytes + bytes(payload).length <= MAX_NAME_LENGTH) {
            return (string(abi.encodePacked(typeCode, "_", payload)), GROUP_NAME_RANDOM_HEX_LENGTH);
        }

        randomHexLength = MAX_NAME_LENGTH - bytes(typeCode).length - GROUP_NAME_SEPARATOR_BYTES;
        return (typeCode, randomHexLength);
    }

    function _nextGroupName(
        string memory groupNameStem,
        uint256 randomHexLength
    ) internal returns (string memory) {
        for (uint256 i = 0; i < 8; i++) {
            string memory randomHex = _randomHex(randomHexLength, _mintNonce);
            string memory groupName = string(abi.encodePacked(groupNameStem, "_", randomHex));
            unchecked {
                _mintNonce++;
            }
            if (!IMemberNFT(GROUP_ADDRESS).isNameUsed(groupName)) {
                return groupName;
            }
        }
        revert ManagerGroupNameUnavailable();
    }

    function _randomHex(uint256 hexLength, uint256 nonce) internal view returns (string memory) {
        bytes memory buffer = new bytes(hexLength);
        uint256 offset = 0;
        uint256 chunkIndex = 0;

        while (offset < hexLength) {
            bytes32 randomHash = keccak256(
                abi.encodePacked(block.chainid, address(this), msg.sender, block.number, nonce, chunkIndex)
            );
            uint256 chunkLength = hexLength - offset > 64 ? 64 : hexLength - offset;
            for (uint256 i = 0; i < chunkLength; i++) {
                uint8 value = uint8(randomHash[i / 2]);
                buffer[offset + i] = i % 2 == 0 ? HEX_SYMBOLS[value >> 4] : HEX_SYMBOLS[value & 0x0f];
            }
            offset += chunkLength;
            chunkIndex++;
        }

        return string(buffer);
    }
}
