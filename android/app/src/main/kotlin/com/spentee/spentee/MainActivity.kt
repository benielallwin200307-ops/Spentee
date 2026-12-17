package com.spentee.spentee

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val SOUND_CHANNEL = "com.spentee.spentee/sound_effects"
    }

    private var soundPool: SoundPool? = null
    private val loadedSounds = mutableMapOf<String, Int>()
    private val readySoundIds = mutableSetOf<Int>()
    private val pendingPlaySoundIds = mutableSetOf<Int>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initSoundPool()
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SOUND_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "prewarm" -> {
                    val paths = call.argument<List<String>>("assetPaths").orEmpty()
                    for (path in paths) {
                        ensureSoundLoaded(path)
                    }
                    result.success(null)
                }
                "playSoundAsset" -> {
                    val assetPath = call.argument<String>("assetPath")
                    if (assetPath.isNullOrBlank()) {
                        result.success(false)
                    } else {
                        result.success(playSoundAsset(assetPath))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun initSoundPool() {
        if (soundPool != null) return
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        soundPool = SoundPool.Builder()
            .setMaxStreams(2)
            .setAudioAttributes(attributes)
            .build()
            .apply {
                setOnLoadCompleteListener { pool, sampleId, status ->
                    if (status == 0) {
                        readySoundIds.add(sampleId)
                        if (pendingPlaySoundIds.remove(sampleId)) {
                            pool.play(sampleId, 1.0f, 1.0f, 1, 0, 1.0f)
                        }
                    } else {
                        pendingPlaySoundIds.remove(sampleId)
                    }
                }
            }
    }

    private fun canPlayUiSound(): Boolean {
        val audioManager =
            getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        if (audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) {
            return false
        }
        val systemVol = audioManager.getStreamVolume(AudioManager.STREAM_SYSTEM)
        val ringVol = audioManager.getStreamVolume(AudioManager.STREAM_RING)
        return systemVol > 0 && ringVol > 0
    }

    private fun ensureSoundLoaded(assetPath: String): Int? {
        initSoundPool()
        loadedSounds[assetPath]?.let { return it }
        val pool = soundPool ?: return null
        return try {
            val lookupKey =
                FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(assetPath)
            val soundId = try {
                assets.openFd(lookupKey).use { afd ->
                    pool.load(afd, 1)
                }
            } catch (_: Exception) {
                val safeName = "spentee_sfx_${assetPath.hashCode()}.wav"
                val outFile = File(cacheDir, safeName)
                if (!outFile.exists() || outFile.length() == 0L) {
                    assets.open(lookupKey).use { input ->
                        outFile.outputStream().use { output ->
                            input.copyTo(output)
                        }
                    }
                }
                pool.load(outFile.absolutePath, 1)
            }
            if (soundId > 0) {
                loadedSounds[assetPath] = soundId
                soundId
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun playSoundAsset(assetPath: String): Boolean {
        if (!canPlayUiSound()) return false
        val pool = soundPool ?: return false
        val soundId = ensureSoundLoaded(assetPath) ?: return false
        return if (readySoundIds.contains(soundId)) {
            pool.play(soundId, 1.0f, 1.0f, 1, 0, 1.0f) != 0
        } else {
            pendingPlaySoundIds.add(soundId)
            true
        }
    }

    override fun onDestroy() {
        loadedSounds.clear()
        readySoundIds.clear()
        pendingPlaySoundIds.clear()
        soundPool?.release()
        soundPool = null
        super.onDestroy()
    }
}
