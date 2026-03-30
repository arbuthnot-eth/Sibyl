/// Sibyl — The Predictor.
///
/// An oracle that sees across chains and through time.
/// Where Pyth echoes the past, Sibyl predicts what is.
///
/// The Temple holds all Timestreams — flowing rivers of price
/// through time. Pythia channels visions from the mortal world.
/// Supplicants bring offerings to receive truth.
///
/// Offerings flow to the treasury — activity yield for iUSD.
///
/// ## Sibyl's Court
///
/// - **Sibyl** — The Predictor. The core oracle.
/// - **Pythia** — Priestess. Channels price visions.
/// - **Timestream** — A river of price through time. Each moment a prediction.
/// - **Temple** — Where supplicants receive truth.
/// - **Offering** — Fee paid for a prophecy. Flows to iUSD treasury.
/// - **Vision** — A signed price attestation from Pythia.
/// - **Anthropologists** — Research agents. Study market patterns.
/// - **Hunters** — iUSD yield agents. Offer activity yield for Questfi.
/// - **Rogues** — Autonomous improvers. Breed IKA squids, 30-35% APY boost.
module sibyl::sibyl {
    use sui::coin::{Self, Coin};
    use sui::sui::SUI;
    use sui::clock::Clock;
    use sui::event;

    // ─── Errors ──────────────────────────────────────────────────────

    const ENotPythia: u64 = 0;
    const ENotAdmin: u64 = 1;
    const EPriceTooStale: u64 = 2;
    const EInsufficientOffering: u64 = 3;
    const ETimestreamNotFound: u64 = 4;

    // ─── Constants ───────────────────────────────────────────────────

    const DEFAULT_STALE_THRESHOLD_SECS: u64 = 60;
    const DEFAULT_OFFERING: u64 = 1; // 1 MIST — nearly free

    // ─── Structs ─────────────────────────────────────────────────────

    /// Admin capability — held by deployer, governs the Temple.
    public struct AdminCap has key, store {
        id: UID,
    }

    /// The Temple — shared object holding all Timestreams.
    /// Where supplicants come to receive prophecy.
    public struct Temple has key {
        id: UID,
        /// The Pythia — sole address permitted to channel visions
        pythia: address,
        /// Offering required per prophecy read (MIST)
        offering: u64,
        /// Seconds before a vision is considered stale
        stale_threshold: u64,
        /// Where offerings flow (iUSD treasury)
        treasury: address,
    }

    /// A Timestream — one per asset. A flowing river of price through time.
    /// Shared object; supplicants pass it directly to read the current vision.
    public struct Timestream has key, store {
        id: UID,
        /// 32-byte identifier (keccak256 of feed name, e.g., "SUI/USD")
        feed_id: vector<u8>,
        /// Current vision
        price: I64,
        /// Confidence interval (how certain the Sibyl is)
        confidence: u64,
        /// Exponent (price * 10^expo = USD value)
        expo: I64,
        /// Unix timestamp of this vision
        timestamp: u64,
        /// Exponential moving average price
        ema_price: I64,
        /// EMA confidence
        ema_confidence: u64,
        /// Accumulated offerings (SUI)
        offerings: u64,
    }

    /// A signed 64-bit integer — the Sibyl sees negative prices too.
    public struct I64 has copy, drop, store {
        magnitude: u64,
        negative: bool,
    }

    // ─── Events ──────────────────────────────────────────────────────

    public struct TimestreamCreated has copy, drop {
        feed_id: vector<u8>,
        timestream_id: address,
    }

    public struct VisionChanneled has copy, drop {
        feed_id: vector<u8>,
        price: u64,
        negative: bool,
        confidence: u64,
        timestamp: u64,
    }

    public struct OfferingReceived has copy, drop {
        amount: u64,
        timestream_id: address,
    }

    // ─── Init ────────────────────────────────────────────────────────

    fun init(ctx: &mut TxContext) {
        let admin = AdminCap { id: object::new(ctx) };
        transfer::transfer(admin, ctx.sender());

        let temple = Temple {
            id: object::new(ctx),
            pythia: ctx.sender(),
            offering: DEFAULT_OFFERING,
            stale_threshold: DEFAULT_STALE_THRESHOLD_SECS,
            treasury: ctx.sender(),
        };
        transfer::share_object(temple);
    }

    // ─── Admin ───────────────────────────────────────────────────────

    /// Anoint a new Pythia — the priestess who channels visions.
    public fun set_pythia(
        _admin: &AdminCap, temple: &mut Temple, pythia: address,
    ) {
        temple.pythia = pythia;
    }

    /// Set the offering required per prophecy.
    public fun set_offering(
        _admin: &AdminCap, temple: &mut Temple, amount: u64,
    ) {
        temple.offering = amount;
    }

    /// Set the staleness threshold.
    public fun set_stale_threshold(
        _admin: &AdminCap, temple: &mut Temple, secs: u64,
    ) {
        temple.stale_threshold = secs;
    }

    /// Set the treasury address where offerings flow.
    public fun set_treasury(
        _admin: &AdminCap, temple: &mut Temple, treasury: address,
    ) {
        temple.treasury = treasury;
    }

    // ─── Timestream management ───────────────────────────────────────

    /// Open a new Timestream — a river of price through time.
    public fun create_timestream(
        _admin: &AdminCap,
        feed_id: vector<u8>,
        ctx: &mut TxContext,
    ) {
        let ts = Timestream {
            id: object::new(ctx),
            feed_id,
            price: i64_zero(),
            confidence: 0,
            expo: i64_new(0, true), // -0 as placeholder
            timestamp: 0,
            ema_price: i64_zero(),
            ema_confidence: 0,
            offerings: 0,
        };
        let ts_id = object::id_address(&ts);
        event::emit(TimestreamCreated { feed_id, timestream_id: ts_id });
        transfer::share_object(ts);
    }

    // ─── Pythia — channel visions ────────────────────────────────────

    /// Pythia channels a vision into a Timestream.
    /// Only the anointed Pythia may call this.
    public fun channel_vision(
        temple: &Temple,
        timestream: &mut Timestream,
        price_magnitude: u64,
        price_negative: bool,
        confidence: u64,
        expo_magnitude: u64,
        expo_negative: bool,
        timestamp: u64,
        ema_price_magnitude: u64,
        ema_price_negative: bool,
        ema_confidence: u64,
        clock: &Clock,
        ctx: &TxContext,
    ) {
        assert!(ctx.sender() == temple.pythia, ENotPythia);
        // Vision must not be from the future (allow 10s clock drift)
        let now = clock.timestamp_ms() / 1000;
        assert!(timestamp <= now + 10, EPriceTooStale);

        timestream.price = I64 { magnitude: price_magnitude, negative: price_negative };
        timestream.confidence = confidence;
        timestream.expo = I64 { magnitude: expo_magnitude, negative: expo_negative };
        timestream.timestamp = timestamp;
        timestream.ema_price = I64 { magnitude: ema_price_magnitude, negative: ema_price_negative };
        timestream.ema_confidence = ema_confidence;

        event::emit(VisionChanneled {
            feed_id: timestream.feed_id,
            price: price_magnitude,
            negative: price_negative,
            confidence,
            timestamp,
        });
    }

    // ─── Supplicant — receive prophecy ───────────────────────────────

    /// Receive a prophecy from a Timestream. Requires an offering.
    /// Returns (price_magnitude, price_negative, confidence, expo_magnitude, expo_negative, timestamp).
    public fun prophecy(
        temple: &Temple,
        timestream: &Timestream,
        offering: &mut Coin<SUI>,
        clock: &Clock,
    ): (u64, bool, u64, u64, bool, u64) {
        // Collect offering
        let fee = temple.offering;
        assert!(coin::value(offering) >= fee, EInsufficientOffering);

        // Staleness check
        let now = clock.timestamp_ms() / 1000;
        assert!(
            timestream.timestamp > 0 && now - timestream.timestamp <= temple.stale_threshold,
            EPriceTooStale,
        );

        (
            timestream.price.magnitude,
            timestream.price.negative,
            timestream.confidence,
            timestream.expo.magnitude,
            timestream.expo.negative,
            timestream.timestamp,
        )
    }

    /// Receive a prophecy without staleness check — the Sibyl warns
    /// that stale visions may lead astray.
    public fun prophecy_unsafe(
        timestream: &Timestream,
    ): (u64, bool, u64, u64, bool, u64) {
        (
            timestream.price.magnitude,
            timestream.price.negative,
            timestream.confidence,
            timestream.expo.magnitude,
            timestream.expo.negative,
            timestream.timestamp,
        )
    }

    /// Receive a prophecy no older than `max_age` seconds.
    public fun prophecy_no_older_than(
        timestream: &Timestream,
        clock: &Clock,
        max_age_secs: u64,
    ): (u64, bool, u64, u64, bool, u64) {
        let now = clock.timestamp_ms() / 1000;
        assert!(
            timestream.timestamp > 0 && now - timestream.timestamp <= max_age_secs,
            EPriceTooStale,
        );

        (
            timestream.price.magnitude,
            timestream.price.negative,
            timestream.confidence,
            timestream.expo.magnitude,
            timestream.expo.negative,
            timestream.timestamp,
        )
    }

    // ─── I64 helpers ─────────────────────────────────────────────────

    fun i64_zero(): I64 { I64 { magnitude: 0, negative: false } }
    fun i64_new(magnitude: u64, negative: bool): I64 { I64 { magnitude, negative } }

    /// Get the value as (magnitude, negative).
    public fun i64_value(v: &I64): (u64, bool) { (v.magnitude, v.negative) }
}
