// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IPostBanSource} from "../IPostBanSource.sol";

interface IGovVotedBanSourceErrors {
    error GroupNotExist(uint256 groupId);
    error BanVoteWeightSourceUnavailable(
        uint256 groupId,
        address source
    );
    error ZeroTargetSenderId();
    error ZeroVoteWeight(
        uint256 groupId,
        uint256 voterId
    );
    error VoteUnchanged(
        uint256 groupId,
        uint256 targetSenderId,
        uint256 voterId
    );
    error VoteNotFound(
        uint256 groupId,
        uint256 targetSenderId,
        uint256 voterId
    );
    error DuplicateMemberId(uint256 memberId);
    error NotMemberOwner(uint256 memberId);
}

interface IGovVotedBanSourceEvents {
    event SenderBanVoteCast(
        uint256 indexed groupId,
        uint256 indexed targetSenderId,
        uint256 indexed voterId,
        bool supportBan,
        uint256 settledWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    );

    event SenderBanVoteCleared(
        uint256 indexed groupId,
        uint256 indexed targetSenderId,
        uint256 indexed voterId,
        bool prevSupportBan,
        uint256 prevSettledWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    );

    event GovSenderBanChanged(
        uint256 indexed groupId,
        uint256 indexed targetSenderId,
        bool listed,
        uint256 totalVoteWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    );
}

interface IGovVotedBanSource is IPostBanSource, IGovVotedBanSourceErrors, IGovVotedBanSourceEvents {
    function GROUP_ADDRESS() external view returns (address);

    function PRECISION() external view returns (uint256);

    function MIN_SUPPORT_TO_OPPOSE_MULTIPLIER() external view returns (uint256);

    function BAN_THRESHOLD_RATIO() external view returns (uint256);

    function voteByTargetSenderId(uint256 groupId, uint256 targetSenderId, uint256 voterId, bool supportBan) external;

    function clearVoteByTargetSenderId(uint256 groupId, uint256 targetSenderId, uint256 voterId) external;

    function refreshVotesByTargetSenderId(uint256 groupId, uint256 targetSenderId, uint256[] calldata voterIds)
        external;

    function voteWeightsBySenderIdsByVoterId(uint256 groupId, uint256[] calldata senderIds, uint256 voterId)
        external
        view
        returns (uint256[] memory supportWeights, uint256[] memory opposeWeights);

    function voteStatusBySenderId(uint256 groupId, uint256 senderId)
        external
        view
        returns (bool banned, uint256 supportWeight, uint256 opposeWeight);

    function voteStatusBySenderIds(uint256 groupId, uint256[] calldata senderIds)
        external
        view
        returns (bool[] memory banned, uint256[] memory supportWeights, uint256[] memory opposeWeights);

    function isSenderIdBannedBatch(uint256 groupId, uint256[] calldata senderIds)
        external
        view
        returns (bool[] memory banned);

    function votedSenderIds(uint256 groupId, uint256 offset, uint256 limit, bool reverse)
        external
        view
        returns (
            uint256[] memory senderIds,
            uint256[] memory supportWeights,
            uint256[] memory opposeWeights,
            uint256[] memory voterCounts,
            uint256 totalCount
        );

    function votersBySenderId(uint256 groupId, uint256 senderId, uint256 offset, uint256 limit, bool reverse)
        external
        view
        returns (
            uint256[] memory voterIds,
            uint256[] memory supportWeights,
            uint256[] memory opposeWeights,
            uint256 totalCount
        );
}
