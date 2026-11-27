extends Control
## CAS.AI example: initialization, fullscreen and banner ads through the public API (`CASMobileAds` autoload).

@onready var _log: RichTextLabel = %Log


func _ready() -> void:
	%InitButton.pressed.connect(_initialize)
	%ConsentButton.pressed.connect(CASMobileAds.show_consent_flow)
	_bind_format(CASMobileAds.interstitial, "Interstitial", %LoadInterstitial, %ShowInterstitial)
	_bind_format(CASMobileAds.rewarded, "Rewarded", %LoadRewarded, %ShowRewarded)
	_bind_format(CASMobileAds.app_open, "App Open", %LoadAppOpen, %ShowAppOpen)
	_bind_banner(CASMobileAds.banner, "Banner", %ToggleBanner)
	_bind_banner(CASMobileAds.mrec, "MREC", %ToggleMrec)
	%MoveBanner.pressed.connect(_move_banner)
	%BufferInterstitial.pressed.connect(_toggle_interstitial_buffer)
	CASMobileAds.mrec.position = CASBanner.Position.TOP_CENTER

	CASMobileAds.initialized.connect(func(status: CASInitStatus): _print("Initialized: %s" % status))
	CASMobileAds.consent_flow_dismissed.connect(func(status: int): _print("Consent flow dismissed: %d" % status))
	CASMobileAds.rewarded.earned_reward.connect(func(info: CASAdContentInfo): _print("Rewarded: earned reward from " + info.source_name))

	_print("CAS SDK " + CASMobileAds.get_sdk_version() if CASMobileAds.is_supported() else "Run on iOS or Android to see ads")


func _initialize() -> void:
	var options := CASInitOptions.new()
	options.test_mode = true # Test ads. Remove before publishing.
	# To test the consent form outside the EU, uncomment (test mode only):
	# options.debug_geography = CASInitOptions.DebugGeography.EEA
	_print("Initialize")
	CASMobileAds.initialize(options)


func _bind_format(ad: CASFullscreenAd, name: String, load_button: Button, show_button: Button) -> void:
	load_button.pressed.connect(func():
		_print(name + ": load")
		ad.load())
	show_button.pressed.connect(func():
		if not ad.is_loaded():
			_print(name + ": not loaded")
		ad.show())
	ad.loaded.connect(func(): _print("%s: loaded, %d ready" % [name, ad.get_loaded_count()]))
	ad.failed_to_load.connect(func(error: CASAdError): _print("%s: failed to load: %s" % [name, error]))
	ad.showed.connect(func(): _print(name + ": showed"))
	ad.failed_to_show.connect(func(error: CASAdError): _print("%s: failed to show: %s" % [name, error]))
	ad.clicked.connect(func(): _print(name + ": clicked"))
	ad.dismissed.connect(func(): _print(name + ": dismissed"))
	ad.impression.connect(func(info: CASAdContentInfo): _print("%s: impression %s" % [name, info]))


func _bind_banner(ad: CASBanner, name: String, toggle_button: Button) -> void:
	toggle_button.pressed.connect(func():
		if ad.is_visible():
			_print(name + ": hide")
			ad.hide()
			toggle_button.text = "Show " + name
			return
		if not ad.is_loaded():
			_print(name + ": load")
			ad.load()
		_print(name + ": show")
		ad.show()
		toggle_button.text = "Hide " + name)
	ad.loaded.connect(func(): _print(name + ": loaded"))
	ad.failed_to_load.connect(func(error: CASAdError): _print("%s: failed to load: %s" % [name, error]))
	ad.clicked.connect(func(): _print(name + ": clicked"))
	ad.impression.connect(func(info: CASAdContentInfo): _print("%s: impression %s" % [name, info]))


## Buffer 0: load() before each show(). Buffer 2: two ads kept loaded automatically.
func _toggle_interstitial_buffer() -> void:
	var interstitial := CASMobileAds.interstitial
	var size := 0 if interstitial.get_preloaded_buffer_size() > 0 else 2
	interstitial.set_preloaded_buffer_size(size)
	%BufferInterstitial.text = "Buffer: %d" % size
	_print("Interstitial: buffer size %d" % size)


func _move_banner() -> void:
	var banner := CASMobileAds.banner
	var top := banner.position == CASBanner.Position.BOTTOM_CENTER
	banner.position = CASBanner.Position.TOP_CENTER if top else CASBanner.Position.BOTTOM_CENTER
	_print("Banner: moved to the " + ("top" if top else "bottom"))


func _print(message: String) -> void:
	print("[CAS.AI example] ", message)
	_log.append_text(message + "\n")