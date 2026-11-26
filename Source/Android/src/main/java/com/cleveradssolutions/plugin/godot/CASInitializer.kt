package com.cleveradssolutions.plugin.godot

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.cleversolutions.ads.ConsentFlow
import com.cleversolutions.ads.InitialConfiguration
import com.cleversolutions.ads.android.CAS
import org.godotengine.godot.Dictionary

internal object CASInitializer {
    private val handler = Handler(Looper.getMainLooper())

    private var casId: String? = null
    private var started = false
    private var lastResult: Dictionary? = null
    private val listeners = LinkedHashSet<(Dictionary) -> Unit>()

    fun isInitialized(): Boolean = started && lastResult?.get("error") == ""

    fun initialize(context: Context, id: String, options: Dictionary, listener: (Dictionary) -> Unit) {
        if (id.isBlank()) {
            listener(errorStatus("CAS ID is empty"))
            return
        }

        if (casId != null && casId != id) {
            listener(errorStatus("Only one CAS ID is supported"))
            return
        }

        listeners.add(listener)

        lastResult?.let { result ->
            if (result["error"] == "") {
                listener(result)
                return
            }
        }

        if (started) return

        started = true
        casId = id

        try {
            val testMode = options["test_mode"] as? Boolean ?: false
            CAS.settings.debugMode = testMode

            (options["target_audience"] as? Number)?.let {
                CAS.settings.taggedAudience = it.toInt()
            }

            val testDeviceIds = (options["test_device_ids"] as? Array<*>)
                    ?.filterIsInstance<String>()
                    ?.toSet()

            if (testDeviceIds != null) {
                CAS.settings.testDeviceIDs = testDeviceIds
            }

            val builder = CAS.buildManager()
                .withCasId(id)
                .withFramework(
                    "Godot",
                    options["framework_version"] as? String ?: "4.7.2"
                )
                .withTestAdMode(testMode)

            val showConsent = options["show_consent_form_if_required"] as? Boolean ?: true
            val geography = (options["debug_geography"] as? Number)?.toInt() ?: -1

            if (!showConsent) {
                builder.withConsentFlow(ConsentFlow(false))
            } else if (geography > 0) {
                builder.withConsentFlow(ConsentFlow().withDebugGeography(geography))
            }

            val extras = options["mediation_extras"] as? Dictionary

            extras?.forEach { (key, value) ->
                if (value is String) {
                    builder.withMediationExtras(key, value)
                }
            }

            builder.withCompletionListener { configuration ->
                handler.post {
                    val result = toStatus(configuration)
                    lastResult = result

                    if (result["error"] != "") {
                        started = false
                    }

                    listeners.toList().forEach {
                        it(result)
                    }
                }
            }

            builder.build(context)
        } catch (error: Exception) {
            started = false
            val result = errorStatus(error.message ?: "CAS initialization failed")
            lastResult = result
            listeners.toList().forEach { it(result) }
        }
    }


    private fun toStatus(config: InitialConfiguration): Dictionary =
        Dictionary().apply {
            put("error", config.error ?: "")
            put("country_code", config.countryCode ?: "")
            put("is_consent_required", config.isConsentRequired)
            put("consent_flow_status", config.consentFlowStatus)
        }


    private fun errorStatus(message: String): Dictionary =
        Dictionary().apply {
            put("error", message)
            put("country_code", "")
            put("is_consent_required", false)
            put("consent_flow_status", 0)
        }

    fun detach(listener: (Dictionary) -> Unit) {
        listeners.remove(listener)
    }
}
