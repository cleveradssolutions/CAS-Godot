package com.cleveradssolutions.plugin.godot

import android.app.Activity
import android.graphics.Rect
import android.os.Build
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.widget.FrameLayout
import com.cleveradssolutions.sdk.AdContentInfo
import com.cleveradssolutions.sdk.AdFormat
import com.cleveradssolutions.sdk.OnAdImpressionListener
import com.cleveradssolutions.sdk.screen.CASAppOpen
import com.cleveradssolutions.sdk.screen.CASInterstitial
import com.cleveradssolutions.sdk.screen.CASRewarded
import com.cleveradssolutions.sdk.screen.ScreenAdContent
import com.cleveradssolutions.sdk.screen.ScreenAdContentCallback
import com.cleversolutions.ads.AdError
import com.cleversolutions.ads.AdSize
import com.cleversolutions.ads.AdViewListener
import com.cleversolutions.ads.ConsentFlow
import com.cleversolutions.ads.android.CAS
import com.cleversolutions.ads.android.CASBannerView
import org.godotengine.godot.Dictionary
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.roundToInt

class CASGodotPlugin(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private const val INTERSTITIAL = 1
        private const val REWARDED = 2
        private const val APP_OPEN = 3
        private const val BANNER = 4
        private const val MREC = 5

        private const val LOADED = 0
        private const val FAILED_TO_LOAD = 1
        private const val SHOWED = 2
        private const val FAILED_TO_SHOW = 3
        private const val CLICKED = 4
        private const val DISMISSED = 5
        private const val IMPRESSION = 6
        private const val EARNED_REWARD = 7

        private const val ERROR_NOT_READY = 1
        private const val ERROR_NOT_INITIALIZED = 7
    }

    private data class ScreenOptions(
        var preloadCount: Int = 0,
        var autoload: Boolean = false,
        var autoshow: Boolean = false,
        var placement: String? = null,
        var minInterval: Int = 0,
        var ssv: String? = null
    )

    private data class BannerOptions(
        var autoload: Boolean = false,
        var placement: String? = null,
        var size: Int = 2,
        var position: Int = 3,
        var offsetX: Int = 0,
        var offsetY: Int = 0,
        var refreshInterval: Int = -1
    )

    private val screens = mapOf(
        INTERSTITIAL to ScreenOptions(),
        REWARDED to ScreenOptions(),
        APP_OPEN to ScreenOptions()
    )

    private val bannersOptions = mapOf(
        BANNER to BannerOptions(),
        MREC to BannerOptions()
    )

    private var casId: String? = null
    private var initialized = false
    private var overlay: FrameLayout? = null

    private var interstitialPool: ScreenAdPool<CASInterstitial>? = null
    private var rewardedPool: ScreenAdPool<CASRewarded>? = null
    private var appOpenPool: ScreenAdPool<CASAppOpen>? = null

    private val banners = LinkedHashMap<Int, CASBannerView>()
    private val bannerLoaded = ConcurrentHashMap<Int, Boolean>()
    private val bannerVisible = ConcurrentHashMap<Int, Boolean>()
    private val bannerRects = ConcurrentHashMap<Int, IntArray>()
    private val bannerSizeKeys = HashMap<Int, String>()

    private val initListener: (Dictionary) -> Unit = { status ->
        runOnHostThread {
            initialized = status["error"] == ""

            if (initialized) {
                casId?.let { ensurePools(it) }
            }

            emitSignal("initialized", status)
        }
    }

    override fun getPluginName() = "CASGodot"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo("initialized", Dictionary::class.java),
        SignalInfo("consent_flow_dismissed", Int::class.javaObjectType),
        SignalInfo("ad_event", Int::class.javaObjectType, Int::class.javaObjectType, Dictionary::class.java)
    )

    override fun onMainCreate(activity: Activity?): View? {
        return activity?.let { host ->
            FrameLayout(host).also { root ->
                overlay = root

                root.addOnLayoutChangeListener { _, left, top, right, bottom,
                        oldLeft, oldTop, oldRight, oldBottom ->

                    val sizeChanged = (right - left) != (oldRight - oldLeft) || (bottom - top) != (oldBottom - oldTop)

                    if (sizeChanged) {
                        root.post {
                            banners.toMap().forEach { (format, view) ->
                                applyBannerOptions(format, view)
                                updateBannerRect(format)
                            }
                        }
                    }
                }

                root.setOnApplyWindowInsetsListener { _, insets ->
                    root.post {
                        banners.toMap().forEach { (format, view) ->
                            applyBannerOptions(format, view)
                            updateBannerRect(format)
                        }
                    }

                    insets
                }
            }
        }
    }

    private fun fire(format: Int, event: Int, data: Dictionary = Dictionary()) {
        runOnHostThread {
            emitSignal("ad_event", format, event, data)
        }
    }

    private fun errorData(code: Int, message: String) = Dictionary().apply {
        put("code", code)
        put("message", message)
    }


    private fun contentData(info: AdContentInfo?, format: Int): Dictionary {
        if (info == null) return Dictionary()

        val placement = if (format <= APP_OPEN) {
            screens[format]?.placement
        } else {
            bannersOptions[format]?.placement
        }

        return Dictionary().apply {
            put("format", info.format.label)
            put("source_name", info.sourceName)
            put("source_id", info.sourceId)
            put("source_unit_id", info.sourceUnitId)
            put("creative_id", info.creativeId ?: "")
            put("revenue", info.revenue)
            put("revenue_precision", info.revenuePrecision)
            put("placement", placement ?: "")
            put("impression_depth", info.impressionDepth)
            put("revenue_total", info.revenueTotal)
        }
    }


    private fun impressionListener(format: Int) = OnAdImpressionListener { info ->
        fire(format, IMPRESSION, contentData(info, format))
    }

    private fun screenCallback(format: Int) = object : ScreenAdContentCallback() {

        override fun onAdLoaded(ad: AdContentInfo) {
            fire(format, LOADED)
        }

        override fun onAdFailedToLoad(adFormat: AdFormat, error: AdError) {
            fire(format, FAILED_TO_LOAD, errorData(error.code, error.message ?: ""))
        }

        override fun onAdFailedToShow(adFormat: AdFormat, error: AdError
        ) {
            fire(format, FAILED_TO_SHOW, errorData(error.code, error.message ?: ""))
        }

        override fun onAdShowed(ad: AdContentInfo) {
            fire(format, SHOWED)
        }

        override fun onAdClicked(ad: AdContentInfo) {
            fire(format, CLICKED)
        }

        override fun onAdDismissed(ad: AdContentInfo) {
            fire(format, DISMISSED)
        }
    }

    @UsedByGodot
    fun initialize(id: String, options: Dictionary) {
        runOnHostThread {
            val host = activity

            if (host == null) {
                val error = Dictionary().apply {
                    put("error", "Android Activity unavailable")
                }
                emitSignal("initialized", error)
                return@runOnHostThread
            }

            val existingId = casId

            if (existingId != null && existingId != id) {
                val error = Dictionary().apply {
                    put("error", "CAS SDK is already configured with another CAS ID")
                    put("country_code", "")
                    put("is_consent_required", false)
                    put("consent_flow_status", 0)
                }

                emitSignal("initialized", error)
                return@runOnHostThread
            }

            casId = id

            CASInitializer.initialize(host, id, options, initListener)
        }
    }

    @UsedByGodot
    fun is_initialized(): Boolean = initialized

    @UsedByGodot
    fun get_sdk_version(): String = CAS.getSDKVersion()

    private fun applyScreenOptions(format: Int, ad: ScreenAdContent) {
        val options = screens[format] ?: return

        ad.isAutoloadEnabled = options.preloadCount > 0 || options.autoload
        ad.placement = options.placement

        when (ad) {
            is CASInterstitial -> {
                ad.isAutoshowEnabled = options.autoshow
                ad.minInterval = options.minInterval
            }

            is CASAppOpen -> {
                ad.isAutoshowEnabled = options.autoshow
            }

            is CASRewarded -> {
                ad.serverSideVerificationData = options.ssv
            }
        }
    }

    private fun ensurePools(id: String) {
        if (interstitialPool == null) {
            interstitialPool = ScreenAdPool {
                CASInterstitial(id).apply {
                    contentCallback = screenCallback(INTERSTITIAL)
                    onImpressionListener = impressionListener(INTERSTITIAL)
                    applyScreenOptions(INTERSTITIAL, this)
                }
            }
        }

        if (rewardedPool == null) {
            rewardedPool = ScreenAdPool {
                CASRewarded(id).apply {
                    contentCallback = screenCallback(REWARDED)
                    onImpressionListener = impressionListener(REWARDED)
                    applyScreenOptions(REWARDED, this)
                }
            }
        }

        if (appOpenPool == null) {
            appOpenPool = ScreenAdPool {
                CASAppOpen(id).apply {
                    contentCallback = screenCallback(APP_OPEN)
                    onImpressionListener = impressionListener(APP_OPEN)
                    applyScreenOptions(APP_OPEN, this)
                }
            }
        }

        updatePool(INTERSTITIAL)
        updatePool(REWARDED)
        updatePool(APP_OPEN)
    }

    private fun updatePool(format: Int) {
        val options = screens[format] ?: return
        val count = maxOf(1, options.preloadCount)
        val autoload = options.preloadCount > 0 || options.autoload

        when (format) {
            INTERSTITIAL -> interstitialPool?.let { pool ->
                pool.setTargetCount(count, autoload)
                pool.forEachAd {
                    applyScreenOptions(format, it)
                }
                if (options.preloadCount > 0) {
                    pool.loadMissing()
                }
            }

            REWARDED -> rewardedPool?.let { pool ->
                pool.setTargetCount(count, autoload)
                pool.forEachAd {
                    applyScreenOptions(format, it)
                }
                if (options.preloadCount > 0) {
                    pool.loadMissing()
                }
            }

            APP_OPEN -> appOpenPool?.let { pool ->
                pool.setTargetCount(count, autoload)
                pool.forEachAd {
                    applyScreenOptions(format, it)
                }
                if (options.preloadCount > 0) {
                    pool.loadMissing()
                }
            }
        }
    }

    @UsedByGodot
    fun preload_ad(format: Int, count: Int) {
        if (format !in INTERSTITIAL..APP_OPEN) return

        runOnHostThread {
            screens[format]?.preloadCount = count.coerceIn(0, 4)

            if (initialized) {
                updatePool(format)
            }
        }
    }

    @UsedByGodot
    fun get_loaded_ad_count(format: Int): Int = when (format) {
        INTERSTITIAL -> interstitialPool?.getLoadedAdCount() ?: 0
        REWARDED -> rewardedPool?.getLoadedAdCount() ?: 0
        APP_OPEN -> appOpenPool?.getLoadedAdCount() ?: 0
        BANNER, MREC -> if (bannerLoaded[format] == true) 1 else 0
        else -> 0
    }

    @UsedByGodot
    fun is_ad_loaded(format: Int): Boolean = get_loaded_ad_count(format) > 0

    @UsedByGodot
    fun load_ad(format: Int) {
        runOnHostThread {
            if (format !in INTERSTITIAL..MREC) {
                fire(format, FAILED_TO_LOAD, errorData(0, "Unsupported ad format: $format"))
                return@runOnHostThread
            }

            val id = casId

            if (id.isNullOrBlank()) {
                fire(format, FAILED_TO_LOAD, errorData(ERROR_NOT_INITIALIZED, "Call CASMobileAds.initialize() before load()"))
                return@runOnHostThread
            }

            try {
                when (format) {
                    INTERSTITIAL, REWARDED, APP_OPEN -> {
                        ensurePools(id)

                        when (format) {
                            INTERSTITIAL ->
                                interstitialPool?.loadMissing()

                            REWARDED ->
                                rewardedPool?.loadMissing()

                            APP_OPEN ->
                                appOpenPool?.loadMissing()
                        }
                    }

                    BANNER, MREC -> {
                        val banner = createBanner(format)

                        if (banner == null) {
                            fire(format, FAILED_TO_LOAD, errorData(0, "Cannot create Android banner view"))
                            return@runOnHostThread
                        }

                        banner.load()
                    }
                }
            } catch (error: Exception) {
                fire(format, FAILED_TO_LOAD, errorData(0, error.message ?: "Ad load failed"))
            }
        }
    }


    @UsedByGodot
    fun show_ad(format: Int) {
        runOnHostThread {
            if (!initialized) {
                fire(format, FAILED_TO_SHOW, errorData(ERROR_NOT_INITIALIZED, "CAS SDK is not initialized"))
                return@runOnHostThread
            }

            if (format !in INTERSTITIAL..MREC) {
                fire(format, FAILED_TO_SHOW, errorData(0, "Unsupported ad format: $format"))
                return@runOnHostThread
            }

            try {
                when (format) {
                    INTERSTITIAL -> {
                        val ad = interstitialPool?.getReadyAdToShow()
                        val host = activity

                        if (host == null) {
                            fire(format, FAILED_TO_SHOW, errorData(0, "Android Activity unavailable"))
                        } else if (ad == null) {
                            notReady(format)
                        } else {
                            ad.show(host)
                        }
                    }

                    REWARDED -> {
                        val ad = rewardedPool?.getReadyAdToShow()
                        val host = activity

                        if (host == null) {
                            fire(format, FAILED_TO_SHOW, errorData(0, "Android Activity unavailable")
                            )
                        } else if (ad == null) {
                            notReady(format)
                        } else {
                            val info = contentData(ad.contentInfo, format)

                            ad.show(host) {
                                fire(format, EARNED_REWARD, info)
                            }
                        }
                    }

                    APP_OPEN -> {
                        val ad = appOpenPool?.getReadyAdToShow()
                        val host = activity

                        if (host == null) {
                            fire(format, FAILED_TO_SHOW, errorData(0, "Android Activity unavailable"))
                        } else if (ad == null) {
                            notReady(format)
                        } else {
                            ad.show(host)
                        }
                    }

                    BANNER, MREC -> {
                        val banner = createBanner(format)

                        if (banner == null) {
                            fire(format, FAILED_TO_LOAD, errorData(0, "Cannot create Android banner view"))
                            return@runOnHostThread
                        }

                        bannerVisible[format] = true
                        banner.visibility = View.VISIBLE

                        applyBannerOptions(format, banner)
                        updateBannerRect(format)

                        if (!banner.isLoaded) {
                            banner.load()
                        }
                    }
                }
            } catch (error: Exception) {
                val event = if (format == BANNER || format == MREC) {
                    FAILED_TO_LOAD
                } else {
                    FAILED_TO_SHOW
                }

                fire(format, event, errorData(0, error.message ?: "Failed to show ad"))
            }
        }
    }


    private fun notReady(format: Int) {
        fire(format, FAILED_TO_SHOW, errorData(ERROR_NOT_READY, "Ad not ready"))
    }

    @UsedByGodot
    fun hide_ad(format: Int) {
        if (format != BANNER && format != MREC) return

        runOnHostThread {
            bannerVisible[format] = false
            banners[format]?.visibility = View.GONE
            bannerRects.remove(format)
        }
    }

    @UsedByGodot
    fun destroy_ad(format: Int) {
        runOnHostThread {
            when (format) {
                INTERSTITIAL -> {
                    interstitialPool?.destroy()
                    interstitialPool = null
                }

                REWARDED -> {
                    rewardedPool?.destroy()
                    rewardedPool = null
                }

                APP_OPEN -> {
                    appOpenPool?.destroy()
                    appOpenPool = null
                }

                BANNER, MREC -> {
                    banners.remove(format)?.let {
                        overlay?.removeView(it)
                        it.destroy()
                    }
                    bannerLoaded.remove(format)
                    bannerVisible.remove(format)
                    bannerRects.remove(format)
                    bannerSizeKeys.remove(format)
                }
            }
        }
    }

    @UsedByGodot
    fun get_ad_content_info(format: Int): Dictionary {
        val info: AdContentInfo? = when (format) {
            INTERSTITIAL -> interstitialPool?.getReadyAdToShow()?.contentInfo
            REWARDED -> rewardedPool?.getReadyAdToShow()?.contentInfo
            APP_OPEN -> appOpenPool?.getReadyAdToShow()?.contentInfo
            BANNER, MREC -> banners[format]?.contentInfo

            else -> null
        }

        return contentData(info, format)
    }

    @UsedByGodot
    fun get_ad_rect(format: Int): IntArray = bannerRects[format]?.clone() ?: intArrayOf()

    @UsedByGodot
    fun set_ad_options(format: Int, options: Dictionary) {
        runOnHostThread {
            if (format in INTERSTITIAL..APP_OPEN) {
                val config = screens[format]
                    ?: return@runOnHostThread

                for ((key, value) in options) {
                    when (key) {
                        "autoload_enabled" -> config.autoload = value as Boolean
                        "autoshow_enabled" ->
                            if (format != REWARDED) {
                                config.autoshow = value as Boolean
                            }
                        "placement" -> config.placement = value as? String
                        "min_interval" ->
                            if (format == INTERSTITIAL) {
                                config.minInterval = (value as Number).toInt()
                            }
                        "server_side_verification_data" ->
                            if (format == REWARDED) {
                                config.ssv = value as? String
                            }
                    }
                }

                if (initialized) updatePool(format)
            } else if (format == BANNER || format == MREC) {
                val config = bannersOptions[format]
                    ?: return@runOnHostThread

                for ((key, value) in options) {
                    when (key) {
                        "autoload_enabled" -> config.autoload = value as Boolean
                        "placement" -> config.placement = value as? String
                        "size" ->
                            if (format == BANNER) {
                                config.size =
                                    (value as Number).toInt()
                            }
                        "position" -> config.position = (value as Number).toInt()
                        "offset_x" -> config.offsetX = (value as Number).toInt()
                        "offset_y" -> config.offsetY = (value as Number).toInt()
                        "refresh_interval" -> config.refreshInterval = (value as Number).toInt()
                    }
                }

                banners[format]?.let { view ->
                    applyBannerOptions(format, view)
                }
            }
        }
    }

    @UsedByGodot
    fun restart_interstitial_interval() {
        CAS.settings.restartInterstitialInterval()
    }

    @UsedByGodot
    fun set_settings(values: Dictionary) {
        runOnHostThread {
            for ((key, value) in values) {
                when (key) {
                    "debug_logging_enabled" -> CAS.settings.debugMode = value as Boolean
                    "ad_sounds_muted" -> CAS.settings.mutedAdSounds = value as Boolean
                    "trial_ad_free_interval" -> CAS.settings.trialAdFreeInterval = (value as Number).toInt()
                    "user_id" -> CAS.targetingOptions.userID = value as? String
                    "user_age" -> CAS.targetingOptions.age = (value as Number).toInt()
                    "user_gender" -> CAS.targetingOptions.gender = (value as Number).toInt()
                    "app_keywords" -> {
                        val words = when (value) {
                            is Array<*> ->
                                value.filterIsInstance<String>()
                            is List<*> ->
                                value.filterIsInstance<String>()
                            else -> emptyList()
                        }
                        CAS.targetingOptions.keywords =
                            words.toSet()
                    }
                    "app_content_url" -> CAS.targetingOptions.contentUrl = value as? String
                    "location_collection_enabled" -> CAS.targetingOptions.locationCollectionEnabled = value as Boolean
                    "pause_game_during_ads" -> Log.w("CASGodot", "Android pause_game_during_ads " + "is not implemented yet")
                }
            }
        }
    }

    @UsedByGodot
    fun show_consent_flow() {
        runOnHostThread {
            val host = activity

            if (host == null) {
                emitSignal("consent_flow_dismissed", 12)
                return@runOnHostThread
            }

            val flow = ConsentFlow()
            flow.uiContext = host
            flow.dismissListener =
                object : ConsentFlow.OnDismissListener {
                    override fun onConsentFlowDismissed(status: Int) {
                        runOnHostThread {
                            emitSignal("consent_flow_dismissed", status)
                        }
                    }
                }

            flow.show()
        }
    }


    private fun getBannerSafeRect(root: FrameLayout): Rect {
        val fallback = Rect(0, 0, root.width, root.height)

        if (root.width <= 0 || root.height <= 0) {
            return fallback
        }

        val decor = activity?.window?.decorView ?: return fallback

        if (decor.width <= 0 || decor.height <= 0) {
            return fallback
        }

        val rootLocation = IntArray(2)
        val decorLocation = IntArray(2)

        root.getLocationOnScreen(rootLocation)
        decor.getLocationOnScreen(decorLocation)

        val rootScreen = Rect(rootLocation[0],
            rootLocation[1],
            rootLocation[0] + root.width,
            rootLocation[1] + root.height
        )

        val safeScreen = Rect(decorLocation[0],
            decorLocation[1],
            decorLocation[0] + decor.width,
            decorLocation[1] + decor.height
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val insets = decor.rootWindowInsets?.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())

            if (insets != null) {
                safeScreen.left += insets.left
                safeScreen.top += insets.top
                safeScreen.right -= insets.right
                safeScreen.bottom -= insets.bottom
            } else {
                decor.getWindowVisibleDisplayFrame(safeScreen)
            }
        } else {
            decor.getWindowVisibleDisplayFrame(safeScreen)
        }

        if (!safeScreen.intersect(rootScreen)) {
            return fallback
        }

        return Rect(safeScreen.left - rootLocation[0],
            safeScreen.top - rootLocation[1],
            safeScreen.right - rootLocation[0],
            safeScreen.bottom - rootLocation[1]
        )
    }



    private fun bannerSize(format: Int, host: Activity, safeWidthPx: Int): AdSize {
        if (format == MREC) {
            return AdSize.MEDIUM_RECTANGLE
        }

        return when (bannersOptions[BANNER]?.size) {
            1 -> AdSize.BANNER
            4 -> AdSize.LEADERBOARD

            else -> {
                if (safeWidthPx <= 0) {
                    AdSize.getAdaptiveBannerInScreen(host)
                } else {
                    val density = host.resources.displayMetrics.density

                    val widthDp = (safeWidthPx / density).roundToInt().coerceAtLeast(1)

                    AdSize.getAdaptiveBanner(host, widthDp)
                }
            }
        }
    }


    private fun createBanner(format: Int): CASBannerView? {
        banners[format]?.let { return it }

        val host = activity ?: return null
        val id = casId ?: return null
        val root = overlay ?: return null
        val config = bannersOptions[format] ?: return null

        val view = CASBannerView(host, id).apply {
            isAutoloadEnabled = config.autoload
            size = bannerSize(format, host, getBannerSafeRect(root).width())
            placement = config.placement

            if (config.refreshInterval >= 0) {
                refreshInterval = config.refreshInterval
            }

            visibility = View.GONE

            adListener = object : AdViewListener {
                override fun onAdViewLoaded(view: CASBannerView) {
                    bannerLoaded[format] = true
                    view.post {
                        updateBannerRect(format)
                        fire(format, LOADED)
                    }
                }

                override fun onAdViewFailed(view: CASBannerView, error: AdError) {
                    fire(format, FAILED_TO_LOAD, errorData(error.code, error.message))
                }

                override fun onAdViewClicked(view: CASBannerView) {
                    fire(format, CLICKED)
                }
            }

            onImpressionListener = impressionListener(format)
        }

        banners[format] = view
        bannerLoaded[format] = false
        bannerVisible[format] = false

        root.addView(view)

        view.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            updateBannerRect(format)
        }

        applyBannerOptions(format, view)

        return view
    }


    private fun applyBannerOptions(format: Int, view: CASBannerView) {
        val config = bannersOptions[format] ?: return
        val host = activity ?: return
        val root = overlay ?: return

        view.isAutoloadEnabled = config.autoload
        view.placement = config.placement

        if (config.refreshInterval >= 0) {
            view.refreshInterval = config.refreshInterval
        }

        if (root.width <= 0 || root.height <= 0) {
            return
        }

        val safe = getBannerSafeRect(root)

        val sizeKey = if (format == MREC) {
            "mrec"
        } else if (config.size == 2) {
            "adaptive:${safe.width()}"
        } else {
            "fixed:${config.size}"
        }

        if (bannerSizeKeys[format] != sizeKey) {
            view.size = bannerSize(format, host, safe.width())

            bannerSizeKeys[format] = sizeKey
        }

        val density = host.resources.displayMetrics.density

        fun dp(value: Int): Int = (value.coerceAtLeast(0) * density).roundToInt()

        val gravity = when (config.position) {
            0 -> Gravity.TOP or Gravity.CENTER_HORIZONTAL
            1 -> Gravity.TOP or Gravity.LEFT
            2 -> Gravity.TOP or Gravity.RIGHT
            3 -> Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            4 -> Gravity.BOTTOM or Gravity.LEFT
            5 -> Gravity.BOTTOM or Gravity.RIGHT
            6 -> Gravity.CENTER
            7 -> Gravity.CENTER_VERTICAL or Gravity.LEFT
            8 -> Gravity.CENTER_VERTICAL or Gravity.RIGHT
            else -> Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
        }

        val leftAnchor = config.position in listOf(1, 4, 7)
        val rightAnchor = config.position in listOf(2, 5, 8)
        val topAnchor = config.position in 0..2
        val bottomAnchor = config.position in 3..5

        val leftMargin = safe.left + if (leftAnchor) dp(config.offsetX) else 0
        val rightMargin = (root.width - safe.right) + if (rightAnchor) dp(config.offsetX) else 0
        val topMargin = safe.top + if (topAnchor) dp(config.offsetY) else 0
        val bottomMargin = (root.height - safe.bottom) + if (bottomAnchor) dp(config.offsetY) else 0

        val current = view.layoutParams as? FrameLayout.LayoutParams

        val changed =
            current == null || current.gravity != gravity ||
                    current.leftMargin != leftMargin ||
                    current.rightMargin != rightMargin ||
                    current.topMargin != topMargin ||
                    current.bottomMargin != bottomMargin

        if (changed) {
            val params = FrameLayout.LayoutParams(FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT, gravity)

            params.leftMargin = leftMargin
            params.rightMargin = rightMargin
            params.topMargin = topMargin
            params.bottomMargin = bottomMargin

            view.layoutParams = params
        }

        view.post {
            updateBannerRect(format)
        }
    }

    private fun updateBannerRect(format: Int) {
        val view = banners[format] ?: return

        if (bannerVisible[format] != true || bannerLoaded[format] != true ||
            view.visibility != View.VISIBLE || view.width <= 0 || view.height <= 0) {
            bannerRects.remove(format)
            return
        }

        val location = IntArray(2)
        view.getLocationOnScreen(location)

        bannerRects[format] = intArrayOf(location[0], location[1], view.width, view.height)
    }

    override fun onMainDestroy() {
        CASInitializer.detach(initListener)

        interstitialPool?.destroy()
        rewardedPool?.destroy()
        appOpenPool?.destroy()

        interstitialPool = null
        rewardedPool = null
        appOpenPool = null

        banners.values.forEach { view ->
            overlay?.removeView(view)
            view.destroy()
        }

        banners.clear()
        bannerLoaded.clear()
        bannerVisible.clear()
        bannerRects.clear()
        bannerSizeKeys.clear()

        overlay?.removeAllViews()
        overlay = null
        initialized = false

        super.onMainDestroy()
    }
}
