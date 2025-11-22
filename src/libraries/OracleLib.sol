// SPDX-License-Identifier: MIT

pragma solidity ^0.8.30;

import {AggregatorV3Interface} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/**
 * @title OracleLib
 * @author @Max
 * @notice This library is used to check the chainlink oracle for stale data
 * and revert if the data is stale
 *
 * we want the DSC Engint to freeze if prices become stale
 */
library OracleLib {
    error OracleLib__StalePrice();

    uint256 private constant STALE_PRICE_THRESHOLD = 3 hours;

    function stalePriceCheck(
        AggregatorV3Interface priceFeed
    ) public view returns (uint80, int256, uint256, uint256, uint80) {
        priceFeed.latestRoundData();
        (
            uint80 roundId,
            int256 price,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = priceFeed.latestRoundData();

        uint256 secondsSince = block.timestamp - updatedAt;
        if (secondsSince > STALE_PRICE_THRESHOLD) {
            revert OracleLib__StalePrice();
        }
        return (roundId, price, startedAt, updatedAt, answeredInRound);
    }
}
