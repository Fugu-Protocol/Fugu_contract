module fugu_contract::math;

use pyth::i64;

// === Errors ===
#[error]
const E_MAX_TOTAL_SHARES: vector<u8> = b"Max total shares exceeded";

// === Constants ===
const WAD: u128 = 18_446_744_073_709_551_616;      // 2^64
const LN2_WAD: u128 = 12_786_308_645_202_655_232;
const MAX_TOTAL_SHARES: u64 = 1_000_000_000;

public fun quote_buy(
    q_yes_old: u64,
    q_yes_virtual: u64,
    q_no_old: u64, 
    q_no_virtual: u64,
    b: u64,
    amount: u64, 
    side: u8
): u64 {
    let q_yes_total = q_yes_old + q_yes_virtual;
    let q_no_total = q_no_old + q_no_virtual;

    let (q_yes_new, q_no_new) = if (side == 1) {
        (q_yes_total + amount, q_no_total) 
    } else {
        (q_yes_total, q_no_total + amount)
    };
    
    
    assert!(q_yes_new <= MAX_TOTAL_SHARES && q_no_new <= MAX_TOTAL_SHARES, E_MAX_TOTAL_SHARES);
    
    // LMSR Cost
    let old_cost = lmsr_cost_fp(q_yes_total, q_no_total, b);
    let new_cost = lmsr_cost_fp(q_yes_new, q_no_new, b);
    
    if (new_cost > old_cost) {
        new_cost - old_cost
    } else {
        0 
    }
}

public fun quote_sell(
    q_yes_old: u64,
    q_yes_virtual: u64,
    q_no_old: u64,
    q_no_virtual: u64,
    b: u64,
    amount: u64,
    side: u8
): u64 {
    let q_yes_total = q_yes_old + q_yes_virtual;
    let q_no_total = q_no_old + q_no_virtual;
    
    let (q_yes_new, q_no_new) = if (side == 1) {
        if (amount > q_yes_total) { return 0 }; 
        (q_yes_total - amount, q_no_total) 
    } else {
         if (amount > q_no_total) { return 0 };
        (q_yes_total, q_no_total - amount)
    };
    
    let old_cost = lmsr_cost_fp(q_yes_total, q_no_total, b);
    let new_cost = lmsr_cost_fp(q_yes_new, q_no_new, b);
    
    if (old_cost > new_cost) {
        old_cost - new_cost
    } else {
        0
    }
}

/// LMSR Cost Function in Fixed Point
/// C = b * ln(e^(qy/b) + e^(qn/b))
public fun lmsr_cost_fp(q_yes: u64, q_no: u64, b: u64): u64 {
    let b_u128 = (b as u128);
    let qy = (q_yes as u128);
    let qn = (q_no as u128);
    
    let x_wad = wad_div(qy, b_u128); // qy / b
    let y_wad = wad_div(qn, b_u128); // qn / b
    
    // ln(e^x + e^y) = a + ln(1 + e^(-|x-y|)) where a = max(x,y)
    let a_wad = if (x_wad >= y_wad) { x_wad } else { y_wad };
    let diff_wad = if (x_wad >= y_wad) { x_wad - y_wad } else { y_wad - x_wad };
    
    let e_neg = exp_neg_fp(diff_wad);
    let ln1p = ln1p_fp(e_neg);
    
    let sum_wad = a_wad + ln1p;
    let c_wad = b_u128 * sum_wad; // Note: b * ln(...) 
    
    // Cost = c_wad * PRICE_SCALE_MIST / WAD
    let result = (c_wad * (1_000_000u64 as u128)) / WAD; // PRICE_SCALE_MIST is 1_000_000
    (result as u64)
}

// === Math Primitives ===

public fun wad_mul(a: u128, b: u128): u128 {
    // (a * b) / WAD
    let res = (a as u256) * (b as u256) / (WAD as u256);
    (res as u128)
}

public fun wad_div(a: u128, b: u128): u128 {
    // (a * WAD) / b
    let res = (a as u256) * (WAD as u256) / (b as u256);
    (res as u128)
}

/// exp(-x) for x >= 0
public fun exp_neg_fp(x_wad: u128): u128 {
    // x = k * ln2 + r
    let k = x_wad / LN2_WAD;
    let r = x_wad % LN2_WAD;
    
    // exp(-r) approx 1 - r + r^2/2 - r^3/6 ...
    let exp_r_pos = exp_pos_small(r); // e^r
    
    // e^-x = e^-(kln2 + r) = (1/2)^k * (1/e^r)
    let res = wad_div(WAD, exp_r_pos); // 1 / e^r
    
    // (1/2)^k is right shift k
    res >> (k as u8)
}

public fun exp_pos_small(x_wad: u128): u128 {
    // Taylor: 1 + x + x^2/2 + x^3/6 + x^4/24
    let one = WAD;
    let x = x_wad;
    let x2 = wad_mul(x, x);
    let x3 = wad_mul(x2, x);
    let x4 = wad_mul(x3, x);
    
    one + x + (x2 / 2) + (x3 / 6) + (x4 / 24)
}

public fun ln1p_fp(x_wad: u128): u128 {
    // Pade approx for ln(1+x) around 0: x*(6+x)/(6+4x)
    let six = 6 * WAD;
    let four = 4 * WAD;
    let num = wad_mul(x_wad, six + x_wad);
    let den = six + wad_mul(four, x_wad);
    wad_div(num, den)
}


/// Calculate LMSR marginal prices for YES and NO
/// Returns (yes_price, no_price) scaled to 6 decimals (1_000_000 = $1.00 = 100%)
/// P_yes = e^(q_yes/b) / (e^(q_yes/b) + e^(q_no/b))
/// P_no = 1 - P_yes
public fun get_marginal_prices(
    q_yes: u64,
    q_yes_virtual: u64,
    q_no: u64,
    q_no_virtual: u64,
    b: u64
): (u64, u64) {
    let q_yes_total = (q_yes + q_yes_virtual as u128);
    let q_no_total = (q_no + q_no_virtual as u128);
    let b_u128 = (b as u128);
    
    // Calculate q/b in WAD
    let x_wad = wad_div(q_yes_total, b_u128); // q_yes / b
    let y_wad = wad_div(q_no_total, b_u128);  // q_no / b
    
    // For numerical stability, use: P_yes = 1 / (1 + e^((q_no - q_yes)/b))
    // This avoids overflow from large exponentials
    
    // Calculate the difference
    let (diff_wad, yes_is_larger) = if (x_wad >= y_wad) {
        (x_wad - y_wad, true)
    } else {
        (y_wad - x_wad, false)
    };
    
    // e^(-diff) where diff = |q_yes/b - q_no/b|
    let exp_neg_diff = exp_neg_fp(diff_wad);
    
    // If yes_is_larger: P_yes = 1 / (1 + e^(-(x-y))) = 1 / (1 + e^(-diff))
    // If no_is_larger:  P_yes = e^(-(y-x)) / (1 + e^(-(y-x))) = e^(-diff) / (1 + e^(-diff))
    
    let price_scale: u128 = 1_000_000; // 6 decimals
    
    let yes_price_wad = if (yes_is_larger) {
        // P_yes = WAD / (WAD + exp_neg_diff)
        wad_div(WAD, WAD + exp_neg_diff)
    } else {
        // P_yes = exp_neg_diff / (WAD + exp_neg_diff)
        wad_div(exp_neg_diff, WAD + exp_neg_diff)
    };
    
    // Scale from WAD to 6 decimals
    let yes_price = ((yes_price_wad * price_scale) / WAD as u64);
    let no_price = (price_scale as u64) - yes_price;
    
    (yes_price, no_price)
}

public fun greater_than_or_equal(a: &i64::I64, b: &i64::I64): bool {
    let a_neg = i64::get_is_negative(a);
    let b_neg = i64::get_is_negative(b);

    if (!a_neg && b_neg) { return true }; // Pos > Neg
    if (a_neg && !b_neg) { return false }; // Neg < Pos

    if (!a_neg && !b_neg) {
        // Both positive
        return i64::get_magnitude_if_positive(a) >= i64::get_magnitude_if_positive(b)
    };

    // Both negative
    // -5 > -10 => 5 < 10
    i64::get_magnitude_if_negative(a) <= i64::get_magnitude_if_negative(b)
}


// Digest: 3hHbekZs9McjzAybtFoZ1SNnFQgDkTQ1xFGFNqkbfTFU
// Package ID: 0x48092661b1945d135a01b29449a16f05933e8bc3e603c5634610c408c39e5353 (also USDC id)
// USDC ID: 0x54186b1c9cce9e8ad2d35609feffc04944b346c707564eac20a711949bae2e4b ???
// GlobalConfig ID: 0x981f76c391d19380dca2cdc2a476f8c8e9c62d59add30d3675720bdba6119ffa
// Treasury Cap: 0xb6d54cd2482cc86e34a7661c03d38fac3ab829d9df3421ddeeb7311bc907dfdf