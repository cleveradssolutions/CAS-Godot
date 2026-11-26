package com.cleveradssolutions.plugin.godot

import com.cleveradssolutions.sdk.screen.ScreenAdContent

internal class ScreenAdPool<T : ScreenAdContent>(private val createAd: () -> T) {
    companion object {
        const val MAX_PRELOADED_ADS = 4
    }

    private val ads = ArrayList<T>(MAX_PRELOADED_ADS)

    @Synchronized
    fun setTargetCount(count: Int, autoload: Boolean) {
        val target = count.coerceIn(1, MAX_PRELOADED_ADS)

        while (ads.size > target) {
            ads.removeAt(ads.lastIndex).destroy()
        }

        while (ads.size < target) {
            ads.add(createAd())
        }

        ads.forEach {
            it.isAutoloadEnabled = autoload
        }
    }

    @Synchronized
    fun loadMissing() {
        ads.forEach { ad ->
            if (!ad.isLoaded) {
                ad.load(null)
            }
        }
    }

    @Synchronized
    fun isLoaded(): Boolean =
        ads.any { it.isLoaded }

    @Synchronized
    fun getLoadedAdCount(): Int =
        ads.count { it.isLoaded }

    @Synchronized
    fun getReadyAdToShow(): T? =
        ads.filter { it.isLoaded }
            .maxByOrNull {
                it.contentInfo?.revenue ?: -1.0
            }

    @Synchronized
    fun forEachAd(action: (T) -> Unit) {
        ads.forEach(action)
    }

    @Synchronized
    fun destroy() {
        ads.forEach { it.destroy() }
        ads.clear()
    }
}
