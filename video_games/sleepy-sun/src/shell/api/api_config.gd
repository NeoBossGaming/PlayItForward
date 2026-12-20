class_name ApiConfig
extends RefCounted
## Where the backend is and who this cabinet is. Read from `user://api.cfg`,
## which a deployment writes once; the defaults point at the local Firebase
## emulator so a developer needs no file at all.
##
##     [backend]
##     mode = "http"                 ; "http" or "mock"
##     base_url = "https://..."      ; functions live at <base_url>/<name>
##     machine_id = "cabinet-1"      ; sent with createOrder and startSession
##     adventure_id = "sleepy_sun"
##     timeout = 8.0                 ; seconds per attempt
##
##     [urls]                        ; optional, one entry per function
##     createOrder = "https://createorder-xyz-uc.a.run.app"
##
## A launch argument `-- --api-url=https://...` overrides base_url, so a
## deployed backend can be tried without writing the file.
##
## Deployed Cloud Functions (2nd gen) each get their own address, so [urls]
## wins over base_url for the functions it names.
##
## Which client the cabinet uses, in order: the launch argument
## `-- --api=http` or `-- --api=mock`, then `mode`, then a default: mock in a
## debug build (editor, tests), http in an exported build.

const PATH := "user://api.cfg"
const DEFAULT_BASE_URL := "http://127.0.0.1:5001/playitforward-e61ce/us-central1"
const DEFAULT_MACHINE_ID := "cabinet-1"
const DEFAULT_ADVENTURE_ID := "sleepy_sun"
const DEFAULT_TIMEOUT := 8.0

var mode: String = ""
var base_url: String = DEFAULT_BASE_URL
var machine_id: String = DEFAULT_MACHINE_ID
var adventure_id: String = DEFAULT_ADVENTURE_ID
var timeout: float = DEFAULT_TIMEOUT
var urls: Dictionary = {}


## Load the file at `path` (missing file = all defaults) and apply the launch
## argument. `args` is injectable for tests.
static func load_config(path: String = PATH, args: PackedStringArray = OS.get_cmdline_user_args()) -> ApiConfig:
	var config := ApiConfig.new()
	var file := ConfigFile.new()
	if file.load(path) == OK:
		config.mode = String(file.get_value("backend", "mode", ""))
		config.base_url = String(file.get_value("backend", "base_url", DEFAULT_BASE_URL))
		config.machine_id = String(file.get_value("backend", "machine_id", DEFAULT_MACHINE_ID))
		config.adventure_id = String(file.get_value("backend", "adventure_id", DEFAULT_ADVENTURE_ID))
		config.timeout = float(file.get_value("backend", "timeout", DEFAULT_TIMEOUT))
		if file.has_section("urls"):
			for key in file.get_section_keys("urls"):
				config.urls[key] = String(file.get_value("urls", key))
	for arg in args:
		if arg.begins_with("--api="):
			config.mode = arg.trim_prefix("--api=")
		elif arg.begins_with("--api-url="):
			config.base_url = arg.trim_prefix("--api-url=")
	return config


## "http" or "mock", after the defaults.
func resolved_mode() -> String:
	if mode == "http" or mode == "mock":
		return mode
	return "mock" if OS.is_debug_build() else "http"


func url_for(function_name: String) -> String:
	if urls.has(function_name):
		return String(urls[function_name])
	return "%s/%s" % [base_url.rstrip("/"), function_name]
