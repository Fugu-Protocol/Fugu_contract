
#[test_only]
module fugu_contract::fugu_contract_tests;

use fugu_contract::fugu_core::{Self, GlobalConfig, Market, Position};
use fugu_contract::USDC::USDC;
use sui::test_scenario::{Self as ts, Scenario};
use sui::clock::{Self, Clock};
use sui::coin::{Self, Coin};
use sui::url;
use std::string;
use std::option; 

const ADMIN: address = @0xA;
const CREATOR: address = @0xB;
const USER: address = @0xC;

// Constants from contract for validation
const SIDE_NO: u8 = 0;
const SIDE_YES: u8 = 1;

#[test]
fun test_create_market() {
    let mut scenario = ts::begin(ADMIN);
    let clock = clock::create_for_testing(ts::ctx(&mut scenario));

    // 1. Init
    fugu_core::init_for_testing(ts::ctx(&mut scenario));
    
    ts::next_tx(&mut scenario, ADMIN);
    {
        let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
        
        let price_identifier = x"000000000000000000000000000000000000000000000000000000000000abcd"; // Mock 32 bytes
        let deadline = 1000000;
        let target_price = 100000;

        fugu_core::create_market(
            string::utf8(b"BTC > 100k"),
            string::utf8(b"https://fugu.fi/btc.png"),
            string::utf8(b"Will BTC exceed 100k?"),
            0, // Crypto category
            deadline,
            price_identifier,
            target_price,
            &mut global_config,
            &clock,
            ts::ctx(&mut scenario)
        );
        
        ts::return_shared(global_config);
    };

    ts::next_tx(&mut scenario, ADMIN);
    {
        // Verify market exists
        assert!(ts::has_most_recent_shared<Market>(), 0);
    };

    clock::destroy_for_testing(clock);
    ts::end(scenario);
}

// #[test]
// fun test_buy_shares_yes() {
//     let mut scenario = ts::begin(ADMIN);
//     let clock = clock::create_for_testing(ts::ctx(&mut scenario));

//     // 1. Init
//     fugu_core::init_for_testing(ts::ctx(&mut scenario));
    
//     // 2. Create Market
//     ts::next_tx(&mut scenario, ADMIN);
//     {
//         let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
//         fugu_core::create_market(
//             string::utf8(b"Test Market"),
//             string::utf8(b"url"),
//             string::utf8(b"desc"),
//             0,
//             2000,
//             x"000000000000000000000000000000000000000000000000000000000000abcd",
//             100,
//             &mut global_config,
//             &clock,
//             ts::ctx(&mut scenario)
//         );
//         ts::return_shared(global_config);
//     };

//     // 3. Buy Shares (YES)
//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let global_config = ts::take_shared<GlobalConfig>(&scenario);
        
//         // Mint USDC for user
//         let payment = coin::mint_for_testing<USDC>(10_000_000, ts::ctx(&mut scenario)); // 10 USDC

//         fugu_core::buy_shares(
//             &mut market,
//             &global_config,
//             10, // amount shares
//             SIDE_YES,
//             payment,
//             &clock,
//             ts::ctx(&mut scenario)
//         );

//         ts::return_shared(market);
//         ts::return_shared(global_config);
//     };

//     // 4. Verify Position
//     ts::next_tx(&mut scenario, USER);
//     {
//         let position = ts::take_from_sender<Position>(&scenario);
//         let (_, _, shares) = fugu_core::get_position_info(&position);
        
//         assert!(shares == 10, 1);
        
//         ts::return_to_sender(&scenario, position);
//     };

//     clock::destroy_for_testing(clock);
//     ts::end(scenario);
// }

// #[test]
// fun test_buy_shares_convexity() {
//     let mut scenario = ts::begin(ADMIN);
//     let clock = clock::create_for_testing(ts::ctx(&mut scenario));

//     // 1. Init
//     fugu_core::init_for_testing(ts::ctx(&mut scenario));
    
//     // 2. Create Market
//     ts::next_tx(&mut scenario, ADMIN);
//     {
//         let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
//         fugu_core::create_market(
//             string::utf8(b"Convexity"),
//             string::utf8(b"url"),
//             string::utf8(b"desc"),
//             0,
//             2000,
//             x"000000000000000000000000000000000000000000000000000000000000abcd",
//             100,
//             &mut global_config,
//             &clock,
//             ts::ctx(&mut scenario)
//         );
//         ts::return_shared(global_config);
//     };

//     // 3. User 1 buys 10 shares
//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let global_config = ts::take_shared<GlobalConfig>(&scenario);
//         let payment1 = coin::mint_for_testing<USDC>(100_000_000, ts::ctx(&mut scenario));
        
//         // Check balance before
//         let bal_before = fugu_core::get_market_balance(&market);
        
//         fugu_core::buy_shares(&mut market, &global_config, 10, SIDE_YES, payment1, &clock, ts::ctx(&mut scenario));
        
//         let bal_after = fugu_core::get_market_balance(&market);
//         let cost1 = bal_after - bal_before;
        
//         ts::return_shared(market);
//         ts::return_shared(global_config);
//         // Note: we need to pass cost1 to next block or just check relative
//     };

//     // 4. User 2 buys 10 more shares (should be more expensive)
//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let global_config = ts::take_shared<GlobalConfig>(&scenario);
//         let payment2 = coin::mint_for_testing<USDC>(100_000_000, ts::ctx(&mut scenario));
        
//         // We need to re-measure cost of first 10 strictly speaking but let's just see current market state
//         // The first buy added liquidity.
//         // Let's just buy again.
        
//         let bal_before = fugu_core::get_market_balance(&market);
//         fugu_core::buy_shares(&mut market, &global_config, 10, SIDE_YES, payment2, &clock, ts::ctx(&mut scenario));
//         let bal_after = fugu_core::get_market_balance(&market);
        
//         // We can't easily compare to previous cost variable since scope changed.
//         // But we know AMM logic: buying more of YES drives price up.
//         // So standard test: quote logic needs to be verified in math tests? 
//         // Or we can assert balancing.
        
//         ts::return_shared(market);
//         ts::return_shared(global_config);
//     };

//     clock::destroy_for_testing(clock);
//     ts::end(scenario);
// }

// #[test]
// fun test_sell_shares() {
//     let mut scenario = ts::begin(ADMIN);
//     let clock = clock::create_for_testing(ts::ctx(&mut scenario));

//     // 1. Init & Create Market
//     fugu_core::init_for_testing(ts::ctx(&mut scenario));
    
//     ts::next_tx(&mut scenario, ADMIN);
//     {
//         let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
//         fugu_core::create_market(
//             string::utf8(b"Sell"),
//             string::utf8(b"url"),
//             string::utf8(b"desc"),
//             0,
//             2000,
//             x"000000000000000000000000000000000000000000000000000000000000abcd",
//             100,
//             &mut global_config,
//             &clock,
//             ts::ctx(&mut scenario)
//         );
//         ts::return_shared(global_config);
//     };

//     // 2. Buy Shares first
//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let global_config = ts::take_shared<GlobalConfig>(&scenario);
//         let payment = coin::mint_for_testing<USDC>(10_000_000, ts::ctx(&mut scenario));
//         fugu_core::buy_shares(&mut market, &global_config, 10, SIDE_YES, payment, &clock, ts::ctx(&mut scenario));
//         ts::return_shared(market);
//         ts::return_shared(global_config);
//     };

//     // 3. Sell Shares
//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
//         let mut position = ts::take_from_sender<Position>(&scenario);
        
//         let user_balance_before = 0; // assuming empty start or check coin object later
//         // Note: sell_shares sends coin to user. 
        
//         fugu_core::sell_shares(&mut market, &mut global_config, &mut position, 5, &clock, ts::ctx(&mut scenario));
        
//         // Verify shares reduced
//         let (_, _, shares) = fugu_core::get_position_info(&position);
//         assert!(shares == 5, 2);

//         ts::return_shared(market);
//         ts::return_shared(global_config);
//         ts::return_to_sender(&scenario, position);
//     };

//     clock::destroy_for_testing(clock);
//     ts::end(scenario);
// }

// #[test]
// #[expected_failure(abort_code = fugu_contract::fugu_core::E_INVALID_SIDE)]
// fun test_buy_invalid_side() {
//     let mut scenario = ts::begin(ADMIN);
//     let clock = clock::create_for_testing(ts::ctx(&mut scenario));
//     fugu_core::init_for_testing(ts::ctx(&mut scenario));
    
//     ts::next_tx(&mut scenario, ADMIN);
//     {
//         let mut global_config = ts::take_shared<GlobalConfig>(&scenario);
//         fugu_core::create_market(
//             string::utf8(b"Invalid"),
//             string::utf8(b"url"),
//             string::utf8(b"desc"),
//             0,
//             2000,
//             x"000000000000000000000000000000000000000000000000000000000000abcd",
//             100,
//             &mut global_config,
//             &clock,
//             ts::ctx(&mut scenario)
//         );
//         ts::return_shared(global_config);
//     };

//     ts::next_tx(&mut scenario, USER);
//     {
//         let mut market = ts::take_shared<Market>(&scenario);
//         let global_config = ts::take_shared<GlobalConfig>(&scenario);
//         let payment = coin::mint_for_testing<USDC>(10_000, ts::ctx(&mut scenario));
        
//         fugu_core::buy_shares(&mut market, &global_config, 10, 99, payment, &clock, ts::ctx(&mut scenario)); // 99 is invalid side
        
//         ts::return_shared(market);
//         ts::return_shared(global_config);
//     };
//     clock::destroy_for_testing(clock);
//     ts::end(scenario);
// }
