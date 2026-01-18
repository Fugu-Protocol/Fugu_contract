module fugu_contract::USDC;

use sui::coin::{Self, TreasuryCap};
use sui::url;

public struct USDC has drop {}

fun init(witness: USDC, ctx: &mut TxContext) {
    let (treasury, metadata) = coin::create_currency(
        witness,
        6,
        b"USDC1",
        b"USD Coin",
        b"USDC for Fugu Testnet",
        option::some(url::new_unsafe_from_bytes(b"https://cryptologos.cc/logos/usd-coin-usdc-logo.png?v=024")), 
        ctx,
    );
    transfer::public_freeze_object(metadata);
    transfer::public_share_object(treasury);
}

public fun mint(
    treasury_cap: &mut TreasuryCap<USDC>,
    amount: u64,
    recipient: address,
    ctx: &mut TxContext,
) {
    let coin = coin::mint(treasury_cap, amount, ctx);
    transfer::public_transfer(coin, recipient)
}



// Tx digest: Ahjvq3s3QwHL5uQQNy65zb9N846yrGHDgTwTriK6itZP
// Package ID: 0x58502cb7f97a55a837144433983674ddff16405e008d0b6423730030f443ba9f
// USDC Object ID: 0xa38032df49c279eed1e51730ecaf0571d6e347cc5f9292c4ba0e818ca040d1af ???
// Treasury Cap: 0xb222f7e39f0553e6730c07523f236ae7feae738a22c6bac964d541cfad723217
