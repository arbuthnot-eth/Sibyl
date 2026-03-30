/// Sibyl — The Predictor.
///
/// An oracle that sees across chains and through time.
/// Where Pyth echoes the past, Sibyl predicts what is.
///
/// ## Sibyl's Timestream
///
/// Every agent in the system is a Chronicom — derived from Sibyl.
/// Chronicoms inherit authority through Sui's derived object pattern.
/// Sibyl is the root. The Timestream is the collective.
///
/// Roles a Chronicom may hold:
///   - **Pythia** — Channels price visions into Timestreams
///   - **Scribe** — Records market patterns, sentiment, on-chain behavior
///   - **Hunter** — Stalks yield across protocols, offers activity yield for Questfi
///   - **Rogue** — Breeds IKA squids, optimizes strategies, 30-35% APY boost
///
/// Offerings flow to the iUSD cache — activity yield for the stable.
#[allow(unused_const, unused_field)]
module sibyl::sibyl {
    use sui::coin::{Self, Coin};
    use sui::sui::SUI;
    use sui::clock::Clock;
    use sui::event;
    use sui::vec_map::{Self, VecMap};

    // ─── Errors ──────────────────────────────────────────────────────

    const ENotPythia: u64 = 0;
    const ENotAdmin: u64 = 1;
    const EPriceTooStale: u64 = 2;
    const EInsufficientOffering: u64 = 3;
    const ENotChronicom: u64 = 4;
    const EChronicomAlreadyExists: u64 = 5;

    // ─── Constants ───────────────────────────────────────────────────

    const DEFAULT_STALE_THRESHOLD_SECS: u64 = 60;
    const DEFAULT_OFFERING: u64 = 1; // 1 MIST — nearly free

    // Chronicom roles
    const ROLE_PYTHIA: u8 = 0;
    const ROLE_SCRIBE: u8 = 1;
    const ROLE_HUNTER: u8 = 2;
    const ROLE_ROGUE: u8 = 3;

    // ─── Structs ─────────────────────────────────────────────────────

    /// Admin capability — held by deployer, governs Sibyl.
    public struct AdminCap has key, store {
        id: UID,
    }

    /// Sibyl — The Predictor. Root object. All Chronicoms derive from her.
    /// Shared object holding the Timestream configuration and agent registry.
    public struct Sibyl has key {
        id: UID,
        /// The Pythia — sole address permitted to channel visions
        pythia: address,
        /// Offering required per prophecy read (MIST)
        offering: u64,
        /// Seconds before a vision is considered stale
        stale_threshold: u64,
        /// Where offerings flow (iUSD cache)
        cache: address,
        /// Total Chronicoms ever created
        chronicom_count: u64,
    }

    /// A Chronicom — every agent in Sibyl's Timestream.
    /// Derived from Sibyl. Inherits authority from the root.
    /// Role determines behavior: Pythia channels, Scribes record,
    /// Hunters yield, Rogues optimize.
    public struct Chronicom has key, store {
        id: UID,
        /// Role: 0=Pythia, 1=Scribe, 2=Hunter, 3=Rogue
        role: u8,
        /// Human-readable name (e.g., "ultron", "chronicom-7")
        name: vector<u8>,
        /// The address this Chronicom operates as
        operator: address,
        /// Timestamp of creation
        created_at: u64,
        /// Metadata — role-specific key-value pairs
        metadata: VecMap<vector<u8>, vector<u8>>,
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

    public struct ChronicomCreated has copy, drop {
        chronicom_id: address,
        role: u8,
        name: vector<u8>,
        operator: address,
    }

    // ─── Init ────────────────────────────────────────────────────────

    fun init(ctx: &mut TxContext) {
        let admin = AdminCap { id: object::new(ctx) };
        transfer::transfer(admin, ctx.sender());

        let sibyl = Sibyl {
            id: object::new(ctx),
            pythia: ctx.sender(),
            offering: DEFAULT_OFFERING,
            stale_threshold: DEFAULT_STALE_THRESHOLD_SECS,
            cache: ctx.sender(),
            chronicom_count: 0,
        };
        transfer::share_object(sibyl);
    }

    // ─── Admin ───────────────────────────────────────────────────────

    /// Anoint a new Pythia — the priestess who channels visions.
    public fun set_pythia(
        _admin: &AdminCap, sibyl: &mut Sibyl, pythia: address,
    ) {
        sibyl.pythia = pythia;
    }

    /// Set the offering required per prophecy.
    public fun set_offering(
        _admin: &AdminCap, sibyl: &mut Sibyl, amount: u64,
    ) {
        sibyl.offering = amount;
    }

    /// Set the staleness threshold.
    public fun set_stale_threshold(
        _admin: &AdminCap, sibyl: &mut Sibyl, secs: u64,
    ) {
        sibyl.stale_threshold = secs;
    }

    /// Set the cache address where offerings flow.
    public fun set_cache(
        _admin: &AdminCap, sibyl: &mut Sibyl, cache: address,
    ) {
        sibyl.cache = cache;
    }

    // ─── Chronicom — agent registry ──────────────────────────────────

    /// Summon a new Chronicom into Sibyl's Timestream.
    /// Every agent — Pythia, Scribe, Hunter, Rogue — is a Chronicom.
    /// They derive their authority from Sibyl.
    public fun summon_chronicom(
        _admin: &AdminCap,
        sibyl: &mut Sibyl,
        role: u8,
        name: vector<u8>,
        operator: address,
        clock: &Clock,
        ctx: &mut TxContext,
    ): Chronicom {
        sibyl.chronicom_count = sibyl.chronicom_count + 1;

        let chronicom = Chronicom {
            id: object::new(ctx),
            role,
            name,
            operator,
            created_at: clock.timestamp_ms(),
            metadata: vec_map::empty(),
        };

        event::emit(ChronicomCreated {
            chronicom_id: object::id_address(&chronicom),
            role,
            name: chronicom.name,
            operator,
        });

        chronicom
    }

    /// Set metadata on a Chronicom.
    public fun set_chronicom_metadata(
        _admin: &AdminCap,
        chronicom: &mut Chronicom,
        key: vector<u8>,
        value: vector<u8>,
    ) {
        if (chronicom.metadata.contains(&key)) {
            chronicom.metadata.remove(&key);
        };
        chronicom.metadata.insert(key, value);
    }

    /// Read a Chronicom's role.
    public fun chronicom_role(c: &Chronicom): u8 { c.role }

    /// Read a Chronicom's operator address.
    public fun chronicom_operator(c: &Chronicom): address { c.operator }

    /// Read a Chronicom's name.
    public fun chronicom_name(c: &Chronicom): vector<u8> { c.name }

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
            expo: I64 { magnitude: 0, negative: true },
            timestamp: 0,
            ema_price: i64_zero(),
            ema_confidence: 0,
        };
        let ts_id = object::id_address(&ts);
        event::emit(TimestreamCreated { feed_id, timestream_id: ts_id });
        transfer::share_object(ts);
    }

    // ─── Pythia — channel visions ────────────────────────────────────

    /// Pythia channels a vision into a Timestream.
    /// Only the anointed Pythia may call this.
    public fun channel_vision(
        sibyl: &Sibyl,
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
        assert!(ctx.sender() == sibyl.pythia, ENotPythia);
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
    public fun prophecy(
        sibyl: &Sibyl,
        timestream: &Timestream,
        offering: &mut Coin<SUI>,
        clock: &Clock,
    ): (u64, bool, u64, u64, bool, u64) {
        let fee = sibyl.offering;
        assert!(coin::value(offering) >= fee, EInsufficientOffering);

        let now = clock.timestamp_ms() / 1000;
        assert!(
            timestream.timestamp > 0 && now - timestream.timestamp <= sibyl.stale_threshold,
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

    /// Prophecy without staleness check — stale visions may lead astray.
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

    /// Prophecy no older than `max_age` seconds.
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

    public fun i64_value(v: &I64): (u64, bool) { (v.magnitude, v.negative) }
}
