module fugu_contract::fugu_core;

use std::string::String;
use sui::event;
use sui::balance::{Self, Balance};
use sui::coin::{Self, Coin};
use sui::url::{Self, Url};
use sui::clock::{Self, Clock}; 
use fugu_contract::USDC::{USDC};
use pyth::price_info::{Self, PriceInfoObject};
use pyth::price_identifier::{Self, PriceIdentifier};
use pyth::pyth;
use pyth::price;
use pyth::i64;
use fugu_contract::math;

////////////////////////////////////////////////////// EVENTS //////////////////////////////////////////
public struct MarketCreatedEvent has copy, drop {
    market_id: ID,
    market_name: String,
    image_url: String,
    description: String,
    creator_address: address,
    category: u8,
    deadline: u64,
    timestamp: u64,
}


public struct PositionOpenedEvent has copy, drop {
    position_id: ID,
    market_id: ID,
    user_address: address,
    timestamp: u64,
}


public struct RedeemEvent has copy, drop {
    redeem_id: ID,
    position_id: ID,
    user_address: address,
    timestamp: u64,
}


public struct PositionClosedEvent has copy, drop {
    position_id: ID,
    market_id: ID,
    user_address: address,
    timestamp: u64,

}


public struct SharesBoughtEvent has copy, drop {
    shares_bought_id: ID,
    position_id: ID,
    market_id: ID,
    user_address: address,
    amount: u64,
    usdc_paid: u64,
    timestamp: u64,
}


public struct SharesSoldEvent has copy, drop {
    shares_sold_id: ID,
    position_id: ID,
    market_id: ID,
    user_address: address,
    amount: u64,
    usdc_paid: u64,
    timestamp: u64,
}


public struct FeeCollectedEvent has copy, drop {
    fee_collected_id: ID,
    position_id: ID,
    market_id: ID,
    user_address: address,
    usdc_received: u64,
    timestamp: u64,
}




////////////////////////////////////////////////////// CONSTANTS //////////////////////////////////////////
const FEE_COLLECTOR_ACCOUNT : address = @0xc72c9c6f90f5806a8571e7a6190269cff0860e952bda98fd50aa993452022b1e;
const FEE_PERCENTAGE : u64 = 10; // 0.1%
const FEE_PERCENTAGE_DENOMINATOR : u64 = 10000;

// === AMM Constants ===
// const MAX_TOTAL_SHARES: u64 = 1_000_000_000;
// const PRICE_SCALE_MIST: u64 = 1_000_000; // 1 USDC (6 decimals)


// Defaults
const DEFAULT_INITIAL_VIRTUAL_PER_SIDE: u64 = 500;
const DEFAULT_B_LIQUIDITY: u64 = 500000; // 500 USDC



////////////////////////////////////////////////////// ERRORS //////////////////////////////////////////
#[error]
const E_NOT_ADMIN : vector<u8> = b"This signer is not admin";

#[error]
const E_MARKET_ALREADY_RESOLVED : vector<u8> = b"Market is already resolved";

#[error]
const E_NOT_PASS_DEADLINE : vector<u8> = b"Market deadline is not pass";

#[error]
const E_INVALID_PRICE_IDENTIFIER : vector<u8> = b"Invalid Price Identifier for this market";

#[error]
const E_INVALID_AMOUNT: vector<u8> = b"Invalid amount";

#[error]
const E_INSUFFICIENT_PAYMENT: vector<u8> = b"Insufficient payment";

#[error]
const E_MARKET_RESOLVED: vector<u8> = b"Market is resolved";

#[error]
const E_INVALID_SIDE: vector<u8> = b"Invalid side";

#[error]
const E_INSUFFICIENT_SHARES: vector<u8> = b"Insufficient shares";

#[error]
const E_INVALID_POSITION_MARKET: vector<u8> = b"Invalid position market";

#[error]
const E_MARKET_DEADLINE_PASSED: vector<u8> = b"Market deadline has passed";

#[error]
const E_NOT_POSITION_OWNER: vector<u8> = b"Not the position owner";

#[error]
const E_MARKET_NOT_RESOLVED: vector<u8> = b"Market is not resolved yet";

#[error]
const E_INSUFFICIENT_BALANCE: vector<u8> = b"Insufficient market balance for payout";

#[error]
const E_MARKET_PAUSED: vector<u8> = b"Market is paused";



////////////////////////////////////////////////////// OBJECTS ///////////////////////////////////////////
public struct GlobalConfig has key, store {
    id: UID,
    admin: address,
    creator: address,
    fee_collector_account: address,
    fee_percentage: u64,
    // AMM Defaults
    default_initial_virtual_per_side: u64,
    default_b_liquidity: u64,
    // Circuit breaker
    is_paused: bool,
}


public struct Market has key, store {
    id: UID,
    market_name: String,
    image_url: Url,
    description: String,
    creator_address: address,
    category: u8,                          // 0: crypto, 1: stocks, 2: assets, 3: economic indicators
    yes_shares: u64,
    no_shares: u64,
    virtual_yes_shares: u64,
    virtual_no_shares: u64,
    b: u64,
    balance: Balance<USDC>,
    outcome: Option<u8>,
    payout_per_share: u64,
    
    // Oracle Config
    price_identifier: PriceIdentifier,
    target_price: i64::I64,

    deadline: u64,
    created_at: u64,
    updated_at: u64,
}


public struct Position has key, store {
    id: UID,
    market_id: ID,
    user_address: address,
    outcome: u8, // 0 for NO, 1 for YES
    shares: u64,
}



////////////////////////////////////////////// MAIN FUNCTIONS ///////////////////////////////////////////
fun init(ctx: &mut TxContext) {
    let global_config = GlobalConfig {
        id: object::new(ctx),
        admin: ctx.sender(),
        creator: ctx.sender(),
        fee_collector_account: FEE_COLLECTOR_ACCOUNT,
        fee_percentage: FEE_PERCENTAGE,
        default_initial_virtual_per_side: DEFAULT_INITIAL_VIRTUAL_PER_SIDE,
        default_b_liquidity: DEFAULT_B_LIQUIDITY,
        is_paused: false,
    };
    transfer::public_share_object(global_config);
}

#[test_only]
public fun init_for_testing(ctx: &mut TxContext) {
    init(ctx);
}


public fun create_market(
    market_name: String,
    image_url: String,
    description: String,
    category: u8,
    deadline: u64,
    // Oracle Config
    price_identifier_bytes: vector<u8>,
    target_price: u64,
    global_config: &mut GlobalConfig,
    clock: &Clock,
    ctx: &mut TxContext,
) {
    // Check if the sender is the admin
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);

    // Create a new market
    let market = Market{
        id: object::new(ctx),
        market_name: market_name,
        image_url: url::new_unsafe(image_url.to_ascii()),                   // Store in Walrus later
        description: description,
        creator_address: ctx.sender(),
        category: category,
        yes_shares: 0,
        no_shares: 0,
        virtual_yes_shares: global_config.default_initial_virtual_per_side,
        virtual_no_shares: global_config.default_initial_virtual_per_side,
        b: global_config.default_b_liquidity,
        balance: balance::zero<USDC>(),
        outcome: option::none(),
        payout_per_share: 0,
        
        // Oracle Config
        price_identifier: price_identifier::from_byte_vec(price_identifier_bytes),
        target_price: i64::new(target_price, false), // Assume positive target price

        deadline: deadline,
        created_at: clock::timestamp_ms(clock),
        updated_at: clock::timestamp_ms(clock),
    };

    event::emit(MarketCreatedEvent {
        market_id: object::id(&market),
        market_name: market.market_name,
        image_url: image_url,
        description: description,
        creator_address: ctx.sender(),
        category: category,
        deadline: deadline,
        timestamp: clock.timestamp_ms(),
    });

    transfer::public_share_object(market);
}


public fun resolve(
    market: &mut Market, 
    price_info_object: &PriceInfoObject,
    clock: &Clock, 
    // ctx: &mut TxContext // No longer needed for admin check? Keep for compatibility or remove?
    // Removing ctx as it's not used if we trustless.
) {
    // Check if the market is already resolved
    assert!(option::is_none(&market.outcome), E_MARKET_ALREADY_RESOLVED);

    // Check if the deadline has passed
    assert!(clock.timestamp_ms() >= market.deadline, E_NOT_PASS_DEADLINE);

    // Pyth Integration
    let max_age = 60; // 60 seconds tolerance
    let price_struct = pyth::get_price_no_older_than(price_info_object, clock, max_age);
    
    // Verify Price ID
    let price_info = price_info::get_price_info_from_price_info_object(price_info_object);
    let price_id = price_info::get_price_identifier(&price_info);
    assert!(price_id == market.price_identifier, E_INVALID_PRICE_IDENTIFIER);

    // Get Price & Resolve
    let price_i64 = price::get_price(&price_struct);
    
    // If price >= target_price, outcome is YES (1). Else NO (0).
    // Assuming target_price is the "strike price".
    let outcome = if (math::greater_than_or_equal(&price_i64, &market.target_price)) {
        1
    } else {
        0
    };

    // Resolve the market
    market.outcome = option::some(outcome);
    market.updated_at = clock.timestamp_ms();

    // Calculate Payout per share
    // Winner takes all collateral / winning shares
    let total_collateral = balance::value(&market.balance);
    let winning_shares = if (outcome == 1) { market.yes_shares } else { market.no_shares };
    
    // Avoid division by zero
    if (winning_shares > 0) {
        market.payout_per_share = total_collateral / winning_shares; // This might be slightly inaccurate due to integer division, but standard for this simple model
    } else {
        market.payout_per_share = 0;
    };
}


/// Buy shares and create a NEW position.
/// Use this for first-time purchases or when buying a different side.
/// If user already has a position for this market/side, use `add_to_position` instead.
public fun buy_shares(
    market: &mut Market, 
    global_config: &GlobalConfig,
    amount: u64, 
    side: u8, // 1 for YES, 0 for NO
    payment: Coin<USDC>, 
    clock: &Clock,
    ctx: &mut TxContext
) {
    // Circuit breaker check
    assert!(!global_config.is_paused, E_MARKET_PAUSED);
    assert!(option::is_none(&market.outcome), E_MARKET_RESOLVED);
    assert!(clock::timestamp_ms(clock) < market.deadline, E_MARKET_DEADLINE_PASSED);
    // side: 1 = YES, 0 = NO (using 0 for NO to match existing outcome options, though 2 was NO in Delphi)
    // User convention in Position struct: 0 for NO, 1 for YES.
    assert!(side == 1 || side == 0, E_INVALID_SIDE);
    assert!(amount > 0, E_INVALID_AMOUNT);


    let cost = math::quote_buy(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares, 
        market.virtual_no_shares,
        market.b,
        amount, 
        side
    );
    let paid_value = coin::value(&payment);
    assert!(paid_value >= cost, E_INSUFFICIENT_PAYMENT);

    // Put payment into market balance
    // If user paid too much, we should refund residue? For simplicity taking exact or failing, 
    // but better UX is to split.
    let payment_coin = payment;
    let mut payment_balance = coin::into_balance(payment_coin);
    let paid_amount = balance::value(&payment_balance);
    
    // Refund excess if any (though quote_buy returns exact cost, user might send coin object with more)
    if (paid_amount > cost) {
        let refund = balance::split(&mut payment_balance, paid_amount - cost);
        let refund_coin = coin::from_balance(refund, ctx);
        transfer::public_transfer(refund_coin, ctx.sender());
    };
    balance::join(&mut market.balance, payment_balance);

    // Update Market State
    if (side == 1) {
        market.yes_shares = market.yes_shares + amount;
    } else {
        market.no_shares = market.no_shares + amount;
    };

    // Create Position
    let position = create_position(market, side, amount, ctx);

    event::emit(SharesBoughtEvent {
        shares_bought_id: object::id(&position),
        position_id: object::id(&position),
        market_id: object::id(market),
        user_address: ctx.sender(),
        amount: amount,
        usdc_paid: cost,
        timestamp: clock::timestamp_ms(clock),
    });

    transfer::public_transfer(position, ctx.sender());
}


/// Add shares to an EXISTING position.
/// Use this when user already has a position for this market/side.
/// The position must match the market and the same side (YES/NO).
public fun add_to_position(
    market: &mut Market,
    global_config: &GlobalConfig,
    position: &mut Position,
    amount: u64,
    payment: Coin<USDC>,
    clock: &Clock,
    ctx: &mut TxContext
) {
    // Circuit breaker check
    assert!(!global_config.is_paused, E_MARKET_PAUSED);
    assert!(option::is_none(&market.outcome), E_MARKET_RESOLVED);
    assert!(clock::timestamp_ms(clock) < market.deadline, E_MARKET_DEADLINE_PASSED);
    assert!(position.user_address == ctx.sender(), E_NOT_POSITION_OWNER);
    assert!(position.market_id == object::id(market), E_INVALID_POSITION_MARKET);
    assert!(amount > 0, E_INVALID_AMOUNT);

    let side = position.outcome;

    let cost = math::quote_buy(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares, 
        market.virtual_no_shares,
        market.b,
        amount, 
        side
    );
    let paid_value = coin::value(&payment);
    assert!(paid_value >= cost, E_INSUFFICIENT_PAYMENT);

    // Handle payment
    let payment_coin = payment;
    let mut payment_balance = coin::into_balance(payment_coin);
    let paid_amount = balance::value(&payment_balance);
    
    // Refund excess if any
    if (paid_amount > cost) {
        let refund = balance::split(&mut payment_balance, paid_amount - cost);
        let refund_coin = coin::from_balance(refund, ctx);
        transfer::public_transfer(refund_coin, ctx.sender());
    };
    balance::join(&mut market.balance, payment_balance);

    // Update Market State
    if (side == 1) {
        market.yes_shares = market.yes_shares + amount;
    } else {
        market.no_shares = market.no_shares + amount;
    };

    // Update existing position (add shares)
    position.shares = position.shares + amount;

    event::emit(SharesBoughtEvent {
        shares_bought_id: object::id(position),
        position_id: object::id(position),
        market_id: object::id(market),
        user_address: ctx.sender(),
        amount: amount,
        usdc_paid: cost,
        timestamp: clock::timestamp_ms(clock),
    });
}


public fun sell_shares(
    market: &mut Market,
    global_config: &mut GlobalConfig,
    position: &mut Position,
    amount: u64,
    clock: &Clock,
    ctx: &mut TxContext
) {
    // Circuit breaker check
    assert!(!global_config.is_paused, E_MARKET_PAUSED);
    assert!(option::is_none(&market.outcome), E_MARKET_RESOLVED);
    assert!(clock::timestamp_ms(clock) < market.deadline, E_MARKET_DEADLINE_PASSED);
    assert!(position.user_address == ctx.sender(), E_NOT_POSITION_OWNER);
    assert!(position.market_id == object::id(market), E_INVALID_POSITION_MARKET);
    assert!(position.shares >= amount, E_INSUFFICIENT_SHARES);
    assert!(amount > 0, E_INVALID_AMOUNT);


    let side = position.outcome;
    let gross_payout = math::quote_sell(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares, 
        market.virtual_no_shares,
        market.b,
        amount, 
        side
    );

    // Calculate fee (fee_percentage is in basis points, e.g., 1000 = 10%)
    let fee_amount = (gross_payout * global_config.fee_percentage) / FEE_PERCENTAGE_DENOMINATOR;
    let net_payout = gross_payout - fee_amount;

    // Update Market
    if (side == 1) {
        market.yes_shares = market.yes_shares - amount;
    } else {
        market.no_shares = market.no_shares - amount;
    };

    // Update Position
    position.shares = position.shares - amount;
    
    // Extract payout from market balance
    let mut payout_balance = balance::split(&mut market.balance, gross_payout);
    
    // Deduct fee and transfer directly to fee collector
    if (fee_amount > 0) {
        let fee_balance = balance::split(&mut payout_balance, fee_amount);
        let fee_coin = coin::from_balance(fee_balance, ctx);
        transfer::public_transfer(fee_coin, global_config.fee_collector_account);
        
        // Emit fee collected event
        let temp_uid = object::new(ctx);
        let fee_event_id = object::uid_to_inner(&temp_uid);
        object::delete(temp_uid);
        
        event::emit(FeeCollectedEvent {
            fee_collected_id: fee_event_id,
            position_id: object::id(position),
            market_id: object::id(market),
            user_address: ctx.sender(),
            usdc_received: fee_amount,
            timestamp: clock::timestamp_ms(clock),
        });
    };
    
    // Transfer net payout to user
    let payout_coin = coin::from_balance(payout_balance, ctx);
    transfer::public_transfer(payout_coin, ctx.sender());

    let temp_uid = object::new(ctx);
    let event_id = object::uid_to_inner(&temp_uid);
    object::delete(temp_uid);

    event::emit(SharesSoldEvent {
        shares_sold_id: event_id,
        position_id: object::id(position),
        market_id: object::id(market),
        user_address: ctx.sender(),
        amount: amount,
        usdc_paid: net_payout,
        timestamp: clock::timestamp_ms(clock),
    });
    
    // If position empty, could destroy? Leaving for now.
    if (position.shares == 0) {
        // user can burn it manually or keep empty
    }
}


public fun redeem(
    market: &mut Market,
    position: Position,
    clock: &Clock,
    ctx: &mut TxContext
) {
    assert!(option::is_some(&market.outcome), E_MARKET_NOT_RESOLVED);
    assert!(position.market_id == object::id(market), E_INVALID_POSITION_MARKET);
    assert!(position.user_address == ctx.sender(), E_NOT_POSITION_OWNER);
    
    let outcome = *option::borrow(&market.outcome);
    let winning_outcome = outcome; // 1 YES, 0 NO
    
    let Position { id, market_id: _, user_address: _, outcome: pos_side, shares } = position;
    
    if (pos_side == winning_outcome && shares > 0) {
        // Calculate payout using pro-rata from remaining balance to handle dust properly
        // This ensures the last redeemer gets all remaining balance, preventing stuck funds
        let remaining_balance = balance::value(&market.balance);
        let winning_shares = if (outcome == 1) { market.yes_shares } else { market.no_shares };
        
        // Pro-rata calculation: my_shares / total_winning_shares * remaining_balance
        // Use u128 for intermediate calculation to avoid overflow
        let payout_amount = if (winning_shares > 0) {
            let payout_u128 = ((shares as u128) * (remaining_balance as u128)) / (winning_shares as u128);
            (payout_u128 as u64)
        } else {
            0
        };
        
        // Safety check: ensure we don't try to withdraw more than available
        let actual_payout = if (payout_amount > remaining_balance) {
            remaining_balance
        } else {
            payout_amount
        };
        
        if (actual_payout > 0) {
            // Update winning shares count BEFORE payout to track remaining shares
            if (outcome == 1) {
                market.yes_shares = market.yes_shares - shares;
            } else {
                market.no_shares = market.no_shares - shares;
            };
            
            let payout_coin = coin::take(&mut market.balance, actual_payout, ctx);
            transfer::public_transfer(payout_coin, ctx.sender());
        };
        
        event::emit(RedeemEvent {
            redeem_id: object::uid_to_inner(&id),
            position_id: object::uid_to_inner(&id),
            user_address: ctx.sender(),
            timestamp: clock::timestamp_ms(clock),
        });
    } else {
        // Lost, no payout - still delete position
    };

    object::delete(id);
}


// public fun close_market() {
//    // Deprecated or reserved for admin closure
// }


fun create_position(
    market: &Market,
    outcome: u8,
    amount: u64,
    ctx: &mut TxContext
): Position {
    let id = object::new(ctx);

    event::emit(PositionOpenedEvent {
        position_id: object::uid_to_inner(&id),
        market_id: object::id(market),
        user_address: ctx.sender(),
        timestamp: 0,
    });

    Position {
        id,
        market_id: object::id(market),
        user_address: ctx.sender(),
        outcome: outcome,
        shares: amount,
    }
}



public fun set_admin(admin_address: address, global_config: &mut GlobalConfig, ctx: &mut TxContext) {
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);
    global_config.admin = admin_address;
}


public fun set_fee_collector_account(fee_collector_account: address, global_config: &mut GlobalConfig, ctx: &mut TxContext) {
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);
    global_config.fee_collector_account = fee_collector_account;
}


public fun set_fee_percentage(fee_percentage: u64, global_config: &mut GlobalConfig, ctx: &mut TxContext) {
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);
    global_config.fee_percentage = fee_percentage;
}


public fun get_admin(global_config: &GlobalConfig) : address {
    global_config.admin
}


public fun get_fee_collector_account(global_config: &GlobalConfig) : address {
    global_config.fee_collector_account
}


public fun get_fee_percentage(global_config: &GlobalConfig) : u64 {
    global_config.fee_percentage
}


public fun get_market_balance(market: &Market): u64 {
    balance::value(&market.balance)
}


public fun is_market_resolved(market: &Market): bool {
    option::is_some(&market.outcome)
}


public fun get_position_info(position: &Position): (ID, address, u64) {
    (position.market_id, position.user_address, position.shares)
}


public fun get_fee_percentage_denominator() : u64 {
    FEE_PERCENTAGE_DENOMINATOR
}


/// Get current YES and NO prices for a market
/// Returns (yes_price, no_price) scaled to 6 decimals
/// Example: 150000 = $0.15 (15%), 850000 = $0.85 (85%)
public fun get_prices(market: &Market): (u64, u64) {
    math::get_marginal_prices(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares,
        market.virtual_no_shares,
        market.b
    )
}


/// Quote the cost to buy a specific amount of shares
/// Returns the USDC cost (6 decimals)
public fun quote_buy_cost(market: &Market, amount: u64, side: u8): u64 {
    math::quote_buy(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares,
        market.virtual_no_shares,
        market.b,
        amount,
        side
    )
}


/// Quote the payout for selling a specific amount of shares
/// Returns the USDC payout (6 decimals, before fees)
public fun quote_sell_payout(market: &Market, amount: u64, side: u8): u64 {
    math::quote_sell(
        market.yes_shares,
        market.virtual_yes_shares,
        market.no_shares,
        market.virtual_no_shares,
        market.b,
        amount,
        side
    )
}


/////////////////////////////////////////////////// PAUSE FUNCTIONS //////////////////////////////////////////////

/// Pause all trading (buy/sell) - Admin only
public fun pause_trading(global_config: &mut GlobalConfig, ctx: &mut TxContext) {
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);
    global_config.is_paused = true;
}


/// Unpause trading - Admin only
public fun unpause_trading(global_config: &mut GlobalConfig, ctx: &mut TxContext) {
    assert!(ctx.sender() == global_config.admin, E_NOT_ADMIN);
    global_config.is_paused = false;
}


/// Check if trading is paused
public fun is_trading_paused(global_config: &GlobalConfig): bool {
    global_config.is_paused
}