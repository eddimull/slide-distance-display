package app.seventh

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Build

/**
 * The metronome's clicks, each at the moment asked for (lib/click_engine.dart).
 *
 * Playing a sound "now" reaches the speaker however much later the phone's
 * audio path takes: on a Galaxy each click built a new deep-buffer track,
 * tens to hundreds of ms late and never the same twice (2026-12-20). Here
 * one low-latency stream runs the whole time, mostly silence, and a click
 * is mixed in at the sample that the track's timestamps say will be heard
 * at its time. Clicks asked for too late to be on time play at once.
 */
class ClickEngine(private val beat: ShortArray, private val accent: ShortArray, val rate: Int) {
    private val track: AudioTrack
    private val lock = Object()

    /** Clicks to play: when each is to be heard (System.nanoTime), accented
     *  or not. Made a frame only when it's mixed, with the track's latest
     *  timestamp: placed sooner, the first ones were off by ~20 ms (asked
     *  before the track had a timestamp; 2026-12-20). */
    private val pending = ArrayList<Pair<Long, Boolean>>()

    /** Clicks being played: the frame each started at, and which. */
    private val sounding = ArrayList<Pair<Long, ShortArray>>()

    @Volatile private var running = true
    private var written = 0L
    private val thread: Thread

    init {
        val min = AudioTrack.getMinBufferSize(
            rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val builder = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_GAME)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build())
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(rate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build())
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(min * 2)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
        }
        track = builder.build()
        track.play()
        thread = Thread({ run() }, "clicks").apply {
            priority = Thread.MAX_PRIORITY
            start()
        }
    }

    /** The frame heard at [nanos] (System.nanoTime), as near as is known. */
    private fun frameAt(nanos: Long): Long {
        val ts = AudioTimestamp()
        if (track.getTimestamp(ts) && ts.framePosition > 0) {
            return ts.framePosition + (nanos - ts.nanoTime) * rate / 1_000_000_000L
        }
        // No timestamp yet (the first moments): what's written plays after
        // what's already queued.
        val head = track.playbackHeadPosition.toLong() and 0xFFFFFFFFL
        return head + (nanos - System.nanoTime()) * rate / 1_000_000_000L
    }

    /** [epochMs] (the wall clock, as Dart's DateTime) on System.nanoTime. */
    private fun nanosOfEpoch(epochMs: Long): Long =
        System.nanoTime() + (epochMs - System.currentTimeMillis()) * 1_000_000L

    /** A click to be heard at [epochMs]. It must come sooner than the stream
     *  is written ahead (latencyMs, ~280 ms on a Galaxy S21) or it plays
     *  late: the metronome hands them over Metronome.lookaheadMs ahead. */
    fun at(epochMs: Long, accented: Boolean) {
        val n = nanosOfEpoch(epochMs)
        synchronized(lock) { pending.add(Pair(n, accented)) }
    }

    fun cancelFrom(epochMs: Long) {
        val n = if (epochMs < 0) Long.MIN_VALUE else nanosOfEpoch(epochMs)
        synchronized(lock) { pending.removeAll { it.first >= n } }
    }

    /** How long a sample written now takes to be heard (ms). */
    fun latencyMs(): Double {
        val now = frameAt(System.nanoTime())
        return (written - now) * 1000.0 / rate
    }

    private fun run() {
        // 2 ms a write: a click lands within a sample of where it's asked.
        val n = rate / 500
        val buf = ShortArray(n)
        while (running) {
            java.util.Arrays.fill(buf, 0)
            synchronized(lock) {
                val it = pending.iterator()
                while (it.hasNext()) {
                    val (nanos, acc) = it.next()
                    val f = frameAt(nanos)
                    // Too late to be on time: at once.
                    if (f < written + n) {
                        sounding.add(Pair(maxOf(f, written), if (acc) accent else beat))
                        it.remove()
                    }
                }
            }
            val done = sounding.iterator()
            while (done.hasNext()) {
                val (start, pcm) = done.next()
                for (i in 0 until n) {
                    val k = written + i - start
                    if (k < 0 || k >= pcm.size) continue
                    buf[i] = (buf[i] + pcm[k.toInt()]).coerceIn(-32768, 32767).toShort()
                }
                if (written + n - start >= pcm.size) done.remove()
            }
            // Only what the track took counts: the clicks are placed by
            // [written]. A write that fails (the track's gone) ends it
            // rather than spin with nothing playing.
            var off = 0
            while (off < n && running) {
                val w = track.write(buf, off, n - off)
                if (w <= 0) {
                    running = false
                    break
                }
                off += w
            }
            written += off
        }
    }

    fun close() {
        running = false
        thread.join(200)
        track.pause()
        track.flush()
        track.release()
    }

    companion object {
        fun nativeRate(): Int =
            AudioTrack.getNativeOutputSampleRate(AudioManager.STREAM_MUSIC).takeIf { it > 0 } ?: 48000
    }
}
