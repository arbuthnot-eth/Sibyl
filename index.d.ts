/**
 * Sibyl — The Predictor.
 */

export declare const SIBYL_PACKAGE: string;
export declare const SIBYL_OBJECT: string;
export declare const ROLE_PYTHIA: 0;
export declare const ROLE_SCRIBE: 1;
export declare const ROLE_HUNTER: 2;
export declare const ROLE_ROGUE: 3;

interface ChannelVisionParams {
  sibylObject?: string;
  timestreamId: string;
  priceMagnitude: number | bigint;
  priceNegative?: boolean;
  confidence: number | bigint;
  expoMagnitude: number | bigint;
  expoNegative?: boolean;
  timestamp: number | bigint;
  emaPriceMagnitude: number | bigint;
  emaPriceNegative?: boolean;
  emaConfidence: number | bigint;
}

interface ProphecyUnsafeParams {
  timestreamId: string;
}

interface SummonChronicomParams {
  adminCapId: string;
  sibylObject?: string;
  role: number;
  name: string;
  operator: string;
}

interface CreateTimestreamParams {
  adminCapId: string;
  feedId: string | Uint8Array;
}

export declare function channelVisionCall(tx: any, params: ChannelVisionParams): any;
export declare function prophecyUnsafeCall(tx: any, params: ProphecyUnsafeParams): any;
export declare function summonChronicomCall(tx: any, params: SummonChronicomParams): any;
export declare function createTimestreamCall(tx: any, params: CreateTimestreamParams): any;
