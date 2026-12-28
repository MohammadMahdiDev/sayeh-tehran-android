## H10 (b): one shared interface for purchases and rewarded ads, with the default "off" backend.
## The game is fully offline: nothing here opens a connection. A real backend (a Bazaar billing or ad
## plugin) would later set `enabled`, answer show_rewarded()/purchase() and emit the signals; until
## then every call says no and the optional «دو برابر انعام» button stays hidden.
extends Node

signal reward_granted(kind: String)
signal purchase_done(sku: String)

var enabled := false   # off by default; no plugin is linked in this build

func available() -> bool:
	return enabled

## Ask for a rewarded ad; true when it was started (reward_granted follows). Off: false, nothing shown.
func show_rewarded(_kind: String) -> bool:
	return false

## Start a purchase; true when it was started (purchase_done follows). Off: false.
func purchase(_sku: String) -> bool:
	return false
