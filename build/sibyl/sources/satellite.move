/// Satellites — Sibyl's flash liquidity system.
///
/// A satellite orbits Sibyl. It launches from the Timestream,
/// provides temporary liquidity, and must return within the same
/// programmable transaction block. The Predictor sees the outcome
/// before the transaction completes.
///
/// Hot potato pattern: `Satellite` has no `drop` or `store` — it MUST
/// be consumed via `land_satellite` in the same PTB or the tx aborts.
///
/// ## Flow
///
/// 1. `launch_satellite<T>(pool, amount)` → `(Coin<T>, Satellite)`
/// 2. Use the coin however you need (register a name, swap, etc.)
/// 3. `land_satellite<T>(pool, satellite, repayment)` — repay ≥ borrowed amount
/// 4. Any surplus in the repayment flows to the iUSD cache
///
/// Satellites enable Rumble Balance: users pay with whatever they have,
/// Sibyl provides what's needed, and the spread feeds the cache.
#[allow(unused_const)]
module sibyl::satellite {
    use sui::coin::{Self, Coin};
    use sui::balance::{Self, Balance};
    use sui::event;

    // ─── Errors ──────────────────────────────────────────────────────

    const EInsufficientRepayment: u64 = 100;
    const EInsufficientLiquidity: u64 = 101;
    const ENotAdmin: u64 = 102;
    const EWrongPool: u64 = 103;

    // ─── Structs ─────────────────────────────────────────────────────

    /// Admin capability — reuse from sibyl module or create separately.
    public struct SatelliteAdminCap has key, store {
        id: UID,
    }

    /// A liquidity pool that can launch satellites.
    /// One pool per token type (NS, SUI, USDC).
    public struct SatellitePool<phantom T> has key {
        id: UID,
        /// Available liquidity
        reserves: Balance<T>,
        /// Where surplus flows (iUSD cache address)
        cache: address,
        /// Total satellites launched (lifetime counter)
        launched: u64,
        /// Total surplus earned (lifetime, in token units)
        surplus_earned: u64,
    }

    /// A satellite in flight — hot potato.
    /// No `drop`, no `store` — must land in the same PTB.
    public struct Satellite {
        /// Which pool this satellite launched from
        pool_id: address,
        /// Amount borrowed (must repay at least this much)
        amount: u64,
    }

    // ─── Events ──────────────────────────────────────────────────────

    public struct SatelliteLaunched has copy, drop {
        pool_id: address,
        amount: u64,
    }

    public struct SatelliteLanded has copy, drop {
        pool_id: address,
        repaid: u64,
        surplus: u64,
    }

    // ─── Init ────────────────────────────────────────────────────────

    fun init(ctx: &mut TxContext) {
        let admin = SatelliteAdminCap { id: object::new(ctx) };
        transfer::transfer(admin, ctx.sender());
    }

    // ─── Admin ───────────────────────────────────────────────────────

    /// Create a new satellite pool for token type T.
    public fun create_pool<T>(
        _admin: &SatelliteAdminCap,
        cache: address,
        ctx: &mut TxContext,
    ) {
        let pool = SatellitePool<T> {
            id: object::new(ctx),
            reserves: balance::zero<T>(),
            cache,
            launched: 0,
            surplus_earned: 0,
        };
        transfer::share_object(pool);
    }

    /// Deposit liquidity into a pool.
    public fun deposit<T>(
        pool: &mut SatellitePool<T>,
        coin: Coin<T>,
    ) {
        balance::join(&mut pool.reserves, coin::into_balance(coin));
    }

    /// Set the cache address where surplus flows.
    public fun set_cache<T>(
        _admin: &SatelliteAdminCap,
        pool: &mut SatellitePool<T>,
        cache: address,
    ) {
        pool.cache = cache;
    }

    // ─── Launch & Land ───────────────────────────────────────────────

    /// Launch a satellite — borrow tokens from the pool.
    /// Returns the borrowed coin and a hot potato that must land.
    public fun launch_satellite<T>(
        pool: &mut SatellitePool<T>,
        amount: u64,
        ctx: &mut TxContext,
    ): (Coin<T>, Satellite) {
        assert!(balance::value(&pool.reserves) >= amount, EInsufficientLiquidity);

        let coin = coin::from_balance(
            balance::split(&mut pool.reserves, amount),
            ctx,
        );

        pool.launched = pool.launched + 1;

        let satellite = Satellite {
            pool_id: object::id_address(pool),
            amount,
        };

        event::emit(SatelliteLaunched {
            pool_id: object::id_address(pool),
            amount,
        });

        (coin, satellite)
    }

    /// Land a satellite — repay the borrowed amount.
    /// Repayment must be ≥ borrowed amount. Any surplus goes to the cache.
    public fun land_satellite<T>(
        pool: &mut SatellitePool<T>,
        satellite: Satellite,
        repayment: Coin<T>,
        ctx: &mut TxContext,
    ) {
        let Satellite { pool_id, amount } = satellite;
        assert!(pool_id == object::id_address(pool), EWrongPool);

        let repaid = coin::value(&repayment);
        assert!(repaid >= amount, EInsufficientRepayment);

        let surplus = repaid - amount;

        if (surplus > 0) {
            // Split surplus → send to cache
            let mut repayment_mut = repayment;
            let surplus_coin = coin::split(&mut repayment_mut, surplus, ctx);
            transfer::public_transfer(surplus_coin, pool.cache);
            // Return principal to pool
            balance::join(&mut pool.reserves, coin::into_balance(repayment_mut));
            pool.surplus_earned = pool.surplus_earned + surplus;
        } else {
            // Exact repayment — all back to pool
            balance::join(&mut pool.reserves, coin::into_balance(repayment));
        };

        event::emit(SatelliteLanded {
            pool_id,
            repaid,
            surplus,
        });
    }

    // ─── Readers ─────────────────────────────────────────────────────

    /// How much liquidity is available in a pool.
    public fun available<T>(pool: &SatellitePool<T>): u64 {
        balance::value(&pool.reserves)
    }

    /// How many satellites have launched from this pool.
    public fun total_launched<T>(pool: &SatellitePool<T>): u64 {
        pool.launched
    }

    /// Total surplus earned by this pool.
    public fun total_surplus<T>(pool: &SatellitePool<T>): u64 {
        pool.surplus_earned
    }
}
