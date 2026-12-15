package top.anticraft.campus_service

import kotlin.math.roundToInt

/** 一帧摆正后的灰度图（供串流编码用）。 */
class GrayFrame(val width: Int, val height: Int, val gray: ByteArray)

/**
 * 把 Camera2 的 Y 平面（传感器方向）按当前屏幕旋转摆正、降到最长边 maxSide。
 * 纯函数，不依赖 Android，方便 JVM 单测。
 *
 * 传感器坐标 (u,v) → 屏幕/照片摆正方向 (X,Y) 的顺时针旋转与 DocCameraActivity 的
 * rotationDegrees() 一致：90 → (1-v, u)，180 → (1-u, 1-v)，270 → (v, 1-u)。
 */
object DocFrameSampler {
    fun uprightSize(width: Int, height: Int, rotationDegrees: Int, maxSide: Int): IntArray {
        val rot = ((rotationDegrees % 360) + 360) % 360
        val swap = rot == 90 || rot == 270
        val uw = if (swap) height else width
        val uh = if (swap) width else height
        val scale = minOf(1f, maxSide.toFloat() / maxOf(uw, uh).toFloat())
        return intArrayOf(
            maxOf(1, (uw * scale).roundToInt()),
            maxOf(1, (uh * scale).roundToInt()),
        )
    }

    fun sampleUpright(
        src: ByteArray,
        width: Int,
        height: Int,
        rotationDegrees: Int,
        maxSide: Int,
    ): GrayFrame {
        val rot = ((rotationDegrees % 360) + 360) % 360
        val dims = uprightSize(width, height, rot, maxSide)
        val outW = dims[0]
        val outH = dims[1]
        val out = ByteArray(outW * outH)
        // 逆映射：摆正后的 (X,Y) 取传感器上的 (u,v)
        for (oy in 0 until outH) {
            val yNorm = (oy + 0.5f) / outH
            val row = oy * outW
            for (ox in 0 until outW) {
                val xNorm = (ox + 0.5f) / outW
                val u: Float
                val v: Float
                when (rot) {
                    90 -> {
                        u = yNorm
                        v = 1f - xNorm
                    }
                    180 -> {
                        u = 1f - xNorm
                        v = 1f - yNorm
                    }
                    270 -> {
                        u = 1f - yNorm
                        v = xNorm
                    }
                    else -> {
                        u = xNorm
                        v = yNorm
                    }
                }
                val sx = (u * width).toInt().coerceIn(0, width - 1)
                val sy = (v * height).toInt().coerceIn(0, height - 1)
                out[row + ox] = src[sy * width + sx]
            }
        }
        return GrayFrame(outW, outH, out)
    }
}
