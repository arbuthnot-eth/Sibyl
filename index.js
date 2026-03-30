/**
 * Sibyl — The Predictor.
 *
 * On-chain oracle for Sui. Every agent is a Chronicom.
 * Timestreams flow price through time. Pythia channels visions.
 * Offerings flow to the iUSD cache.
 *
 * @module @sibyl/core
 */

// Mainnet addresses
export const SIBYL_PACKAGE = '0xcd787d2254d8b2befa32124b3ae2cf1e467e2ac82da0d171d427ebe332eae582';
export const SIBYL_OBJECT = '0xb3f09f60aa83c1e3c522f533ac3954a34e2a6724da510c81a8cd40d8b6a5e4d3';

// Chronicom roles
export const ROLE_PYTHIA = 0;
export const ROLE_SCRIBE = 1;
export const ROLE_HUNTER = 2;
export const ROLE_ROGUE = 3;

/**
 * Build a `channel_vision` Move call for a PTB.
 * Pythia uses this to push a price update into a Timestream.
 */
export function channelVisionCall(tx, {
  sibylObject = SIBYL_OBJECT,
  timestreamId,
  priceMagnitude,
  priceNegative = false,
  confidence,
  expoMagnitude,
  expoNegative = true,
  timestamp,
  emaPriceMagnitude,
  emaPriceNegative = false,
  emaConfidence,
}) {
  return tx.moveCall({
    package: SIBYL_PACKAGE,
    module: 'sibyl',
    function: 'channel_vision',
    arguments: [
      tx.object(sibylObject),
      tx.object(timestreamId),
      tx.pure.u64(priceMagnitude),
      tx.pure.bool(priceNegative),
      tx.pure.u64(confidence),
      tx.pure.u64(expoMagnitude),
      tx.pure.bool(expoNegative),
      tx.pure.u64(timestamp),
      tx.pure.u64(emaPriceMagnitude),
      tx.pure.bool(emaPriceNegative),
      tx.pure.u64(emaConfidence),
      tx.object.clock(),
    ],
  });
}

/**
 * Build a `prophecy_unsafe` read call (no offering needed, no staleness check).
 */
export function prophecyUnsafeCall(tx, { timestreamId }) {
  return tx.moveCall({
    package: SIBYL_PACKAGE,
    module: 'sibyl',
    function: 'prophecy_unsafe',
    arguments: [tx.object(timestreamId)],
  });
}

/**
 * Build a `summon_chronicom` call — create a new agent in Sibyl's Timestream.
 */
export function summonChronicomCall(tx, {
  adminCapId,
  sibylObject = SIBYL_OBJECT,
  role,
  name,
  operator,
}) {
  return tx.moveCall({
    package: SIBYL_PACKAGE,
    module: 'sibyl',
    function: 'summon_chronicom',
    arguments: [
      tx.object(adminCapId),
      tx.object(sibylObject),
      tx.pure.u8(role),
      tx.pure.vector('u8', Array.from(new TextEncoder().encode(name))),
      tx.pure.address(operator),
      tx.object.clock(),
    ],
  });
}

/**
 * Build a `create_timestream` call — open a new price feed.
 */
export function createTimestreamCall(tx, {
  adminCapId,
  feedId,
}) {
  return tx.moveCall({
    package: SIBYL_PACKAGE,
    module: 'sibyl',
    function: 'create_timestream',
    arguments: [
      tx.object(adminCapId),
      tx.pure.vector('u8', typeof feedId === 'string'
        ? Array.from(new TextEncoder().encode(feedId))
        : feedId),
    ],
  });
}
