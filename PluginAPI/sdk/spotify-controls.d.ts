// SPDX-License-Identifier: MIT
export type SpotifyControlInput =
  | { bundle_id: "com.spotify.client"; operation: "play_pause" | "volume" | "next_checked" | "toggle_shuffle" | "toggle_repeat"; arguments?: Record<string, never> }
  | { bundle_id: "com.spotify.client"; operation: "set_volume"; arguments: { volume: number } }
  | { bundle_id: "com.spotify.client"; operation: "adjust_volume"; arguments: { delta: number } }
  | { bundle_id: "com.spotify.client"; operation: "adjust_position"; arguments: { delta: number } }
  | { bundle_id: "com.spotify.client"; operation: "play_track"; arguments: { uri: string } };
/** Runtime validates finite integers: volume 0..100, volume delta -100..100, position delta -3600..3600 seconds. */
export interface SpotifyVolume { volume: number; }
export interface SpotifyNextOutcome { outcome: "changed" | "unconfirmed" | "no_current_track" | "stopped"; }
export interface SpotifyShuffle { shuffling: boolean; }
export interface SpotifyRepeat { repeating: boolean; }
export interface SpotifyPosition { position: number; }
export interface SpotifyControlCallable {
  (input: Extract<SpotifyControlInput, {operation:"set_volume" | "adjust_volume"}>): SpotifyVolume;
  (input: {bundle_id:"com.spotify.client";operation:"volume";arguments?:Record<string,never>}): SpotifyVolume;
  (input: {bundle_id:"com.spotify.client";operation:"next_checked";arguments?:Record<string,never>}): SpotifyNextOutcome;
  (input: {bundle_id:"com.spotify.client";operation:"play_pause";arguments?:Record<string,never>}): null;
  (input: {bundle_id:"com.spotify.client";operation:"toggle_shuffle";arguments?:Record<string,never>}): SpotifyShuffle;
  (input: {bundle_id:"com.spotify.client";operation:"toggle_repeat";arguments?:Record<string,never>}): SpotifyRepeat;
  (input: Extract<SpotifyControlInput, {operation:"adjust_position"}>): SpotifyPosition;
  (input: Extract<SpotifyControlInput, {operation:"play_track"}>): null;
}
