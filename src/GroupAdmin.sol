// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupAdmin} from "./interfaces/IGroupAdmin.sol";
import {MemberOwner} from "@action/MemberOwner.sol";
import {IMemberNFT} from "@core/interfaces/IMemberNFT.sol";
import {Uint256Set} from "@libs/Uint256Set.sol";

contract GroupAdmin is IGroupAdmin {
    using Uint256Set for Uint256Set.Storage;

    address public immutable GROUP_ADDRESS;
    uint256 public immutable MAX_ADMIN_IDS;

    mapping(uint256 => Uint256Set.Storage) internal _adminIdsByGroupId;

    // forge-lint: disable-next-item(missing-zero-check)
    constructor(address groupAddress, uint256 maxAdminIds) {
        GROUP_ADDRESS = groupAddress;
        MAX_ADMIN_IDS = maxAdminIds;
    }

    function addAdmins(uint256 groupId, uint256 operatorId, uint256[] calldata adminIdList)
        external
        onlyGroupOwner(groupId, operatorId)
    {
        _checkAdminIdList(adminIdList);
        Uint256Set.Storage storage adminIdSet = _adminIdsByGroupId[groupId];
        _checkAdminIdsLimit(adminIdSet, groupId, adminIdList);

        for (uint256 i = 0; i < adminIdList.length; i++) {
            _addAdminId(adminIdSet, groupId, operatorId, adminIdList[i]);
        }
    }

    function removeAdmins(uint256 groupId, uint256 operatorId, uint256[] calldata adminIdList)
        external
        onlyGroupOwner(groupId, operatorId)
    {
        _checkAdminIdList(adminIdList);

        Uint256Set.Storage storage adminIdSet = _adminIdsByGroupId[groupId];
        for (uint256 i = 0; i < adminIdList.length; i++) {
            uint256 adminId = adminIdList[i];
            _removeAdminId(adminIdSet, groupId, operatorId, adminId);
        }
    }

    function isAdminId(uint256 groupId, uint256 adminId) external view returns (bool) {
        return _adminIdsByGroupId[groupId].contains(adminId);
    }

    function adminIds(uint256 groupId) external view returns (uint256[] memory adminIdList) {
        (adminIdList,) = _adminIdsByGroupId[groupId].values(0, type(uint256).max, false);
    }

    function _addAdminId(
        Uint256Set.Storage storage adminIdSet,
        uint256 groupId,
        uint256 operatorId,
        uint256 adminId
    ) internal {
        if (!adminIdSet.add(adminId)) {
            return;
        }

        _emitAdminChanged(groupId, adminId, operatorId, true);
    }

    function _removeAdminId(
        Uint256Set.Storage storage adminIdSet,
        uint256 groupId,
        uint256 operatorId,
        uint256 adminId
    ) internal {
        if (!adminIdSet.remove(adminId)) {
            return;
        }

        _emitAdminChanged(groupId, adminId, operatorId, false);
    }

    function _emitAdminChanged(uint256 groupId, uint256 adminId, uint256 operatorId, bool listed) internal {
        emit AdminChanged({
            groupId: groupId,
            adminId: adminId,
            operatorId: operatorId,
            operator: msg.sender,
            listed: listed
        });
    }

    function _checkAdminIdList(uint256[] calldata adminIdList) internal view {
        for (uint256 i = 0; i < adminIdList.length; i++) {
            IMemberNFT(GROUP_ADDRESS).ownerOf(adminIdList[i]);
            for (uint256 j = 0; j < i; j++) {
                if (adminIdList[i] == adminIdList[j]) {
                    revert DuplicateMemberId(adminIdList[i]);
                }
            }
        }
    }

    function _newAdminIdsCount(Uint256Set.Storage storage adminIdSet, uint256[] calldata adminIdList)
        internal
        view
        returns (uint256 count)
    {
        for (uint256 i = 0; i < adminIdList.length; i++) {
            if (!adminIdSet.contains(adminIdList[i])) {
                count++;
            }
        }
    }

    function _checkAdminIdsLimit(
        Uint256Set.Storage storage adminIdSet,
        uint256 groupId,
        uint256[] calldata adminIdList
    )
        internal
        view
    {
        uint256 count = adminIdSet.count() + _newAdminIdsCount(adminIdSet, adminIdList);
        if (count > MAX_ADMIN_IDS) {
            revert AdminIdsLimitExceeded(groupId, count, MAX_ADMIN_IDS);
        }
    }

    modifier onlyGroupOwner(
        uint256 groupId,
        uint256 operatorId
    ) {
        address owner = _groupOwnerOrRevert(groupId);
        if (operatorId != groupId || msg.sender != owner) {
            revert NotGroupOperator(groupId, operatorId);
        }
        _;
    }

    function _groupOwnerOrRevert(uint256 groupId) internal view returns (address owner) {
        owner = MemberOwner.ownerOrZero(GROUP_ADDRESS, groupId);
        if (owner == address(0)) {
            revert GroupNotExist(groupId);
        }
    }
}
