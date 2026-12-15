package top.anticraft.campus_service

import java.util.Arrays
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import top.anticraft.campus_service.QuadMath.isConvexQuad
import top.anticraft.campus_service.QuadMath.orderQuad
import top.anticraft.campus_service.QuadMath.quadArea
import top.anticraft.campus_service.QuadMath.quadIsDegenerate
import top.anticraft.campus_service.QuadMath.quadMinSide

/**
 * 文档边缘四边形检测（纯 Kotlin，无 Android 依赖）。
 *
 * 管线参考 CamScanner pageScan 的经典 CV 思路（Canny/Hough 直线 + 轮廓 + 四边形评分），
 * 同时对齐拓展侧 detectQuad 的参数区间：
 * 1) 3×3 高斯平滑 → Sobel 梯度幅值 → 99.5% 分位归一 → 大津阈值（与 99 分位 25% 取小）；
 * 2) 两档阈值（base / 0.65×base）分别做膨胀 ×2 → 4 连通域 → 小噪点过滤 → 边界点凸包 →
 *    四极值角 → 面积最大化微调 → 四边总体最小二乘拟合求交；
 * 3) 亮度轮廓候选：Otsu 分出纸面区域（亮/暗各试一次）+ 形态学闭运算去文字孔洞 →
 *    最大连通域边界 → 凸包 + 拟合，补上「纸边对比度低、梯度弱」的场景；
 * 4) Hough 直线候选：梯度图累计直线，取最强的近竖直线与近水平线两两求交成四边形；
 * 5) 统一评分：边缘支持度 0.65 + 覆盖率 0.35，取最高；跨阈值边界再合并拟合一次。
 *
 * 检测结果为检测图归一化坐标 TL,TR,BR,BL（x 向右、y 向下）；调用方再转换到屏幕/照片方向。
 */
class DocQuadDetector {

    data class Result(
        val quad: FloatArray?,
        val score: Float,
        val support: Float,
        val coverage: Float,
        val source: String = "",
    )

    private class Candidate(
        var quad: FloatArray,
        var score: Float,
        var support: Float,
        var coverage: Float,
        val source: String,
    )

    private var w = 0
    private var h = 0
    private var n = 0

    private var gaussTmp = FloatArray(0)
    private var blurred = FloatArray(0)
    private var mag = FloatArray(0)
    private var mag8 = IntArray(0)
    private val pctHist = IntArray(1024)
    private val otsuHist = IntArray(256)

    private var edgeRaw = ByteArray(0)
    private var maskA = ByteArray(0)
    private var maskB = ByteArray(0)
    private var dilScratch = ByteArray(0)
    private var labels = IntArray(0)
    private var stack = IntArray(0)
    private var comp = IntArray(0)
    private var boundary = IntArray(0)
    private var hullBuf = IntArray(0)
    private var edgeBuf = IntArray(0)
    private var houghAcc = IntArray(0)

    private val cosT = FloatArray(180) { cos(it * Math.PI / 180.0).toFloat() }
    private val sinT = FloatArray(180) { sin(it * Math.PI / 180.0).toFloat() }

    fun detect(gray: ByteArray, width: Int, height: Int, minArea: Float = 0.05f): Result {
        if (width < 32 || height < 32 || gray.size < width * height) {
            return Result(null, 0f, 0f, 0f)
        }
        ensure(width, height)
        blurGray(gray, width, height)
        sobel(width, height)

        var top = 0f
        for (i in 0 until n) if (mag[i] > top) top = mag[i]
        if (top < 4f) return Result(null, 0f, 0f, 0f)
        val invTop = 255f / top
        for (i in 0 until n) {
            val v = (mag[i] * invTop + 0.5f).toInt()
            mag8[i] = if (v > 255) 255 else if (v < 0) 0 else v
        }
        val p99 = percentileMag(0.99)
        val otsu = otsuThreshold(mag8)
        val otsuRaw = (otsu / 255f) * top
        val base = max(10f, min(otsuRaw, max(10f, p99 * 0.25f)))
        val thresholds = floatArrayOf(base, max(7f, base * 0.65f))
        val minPixels = max(12, (n * 0.002f).toInt())
        val radius = max(3, (min(width, height) * 0.04f).roundToInt())

        var best: Candidate? = null
        var mergedPts = IntArray(0)
        var mergedCount = 0
        var boundarySets = 0
        val minSideLimit = min(width, height) * 0.14f

        for (ti in 0 until 2) {
            val thr = thresholds[ti]
            buildEdgeMask(thr)
            filterComponents(maskB, width, height, minPixels, maskA)
            val bCount = collectBoundary(maskA, width, height, boundary)
            if (bCount < 8) continue

            if (mergedCount == 0) {
                mergedPts = boundary.copyOf(bCount)
                mergedCount = bCount
            } else {
                val grownPts = IntArray(mergedCount + bCount)
                System.arraycopy(mergedPts, 0, grownPts, 0, mergedCount)
                System.arraycopy(boundary, 0, grownPts, mergedCount, bCount)
                mergedPts = grownPts
                mergedCount += bCount
            }
            boundarySets += 1

            val cands = candidatesFromBoundary(boundary, bCount, width, height, minArea, minSideLimit, radius)
            for (cand in cands) {
                val support = edgeSupport(mag, width, height, cand, thr)
                val coverage = (quadArea(cand) / n.toFloat()).coerceIn(0f, 1f)
                val score = support * 0.65f + coverage * 0.35f
                if (best == null || score > best.score) {
                    best = Candidate(cand.copyOf(), score, support, coverage, if (ti == 0) "edge" else "edge2")
                }
            }
        }

        // 亮度轮廓候选：补低对比 / 纸边被阴影吃掉一段的情况
        try {
            for (invert in booleanArrayOf(false, true)) {
                val cands = brightRegionCandidates(width, height, minArea, minSideLimit, radius, invert)
                for (cand in cands) {
                    val support = edgeSupport(mag, width, height, cand, base)
                    val coverage = (quadArea(cand) / n.toFloat()).coerceIn(0f, 1f)
                    val score = support * 0.65f + coverage * 0.35f
                    if (best == null || score > best.score) {
                        best = Candidate(cand.copyOf(), score, support, coverage, if (invert) "brightInv" else "bright")
                    }
                }
            }
        } catch (_: Exception) {
        }

        // Hough 直线候选：长直边被文字/阴影切断时把边补回来
        try {
            val hc = houghBest(width, height, base, mergedPts, mergedCount, minArea, minSideLimit, radius)
            if (hc != null) {
                val support = edgeSupport(mag, width, height, hc, base)
                val coverage = (quadArea(hc) / n.toFloat()).coerceIn(0f, 1f)
                val score = support * 0.65f + coverage * 0.35f
                if (best == null || score > best.score) {
                    best = Candidate(hc.copyOf(), score, support, coverage, "hough")
                }
            }
        } catch (_: Exception) {
        }

        if (best == null) return Result(null, 0f, 0f, 0f)

        // 两个阈值档的边界合起来再拟合一次（和拓展侧一致）
        if (boundarySets > 1 && mergedCount > 8) {
            val cur = best.quad
            val fitted = fitQuadFromLines(mergedPts, mergedCount, width, height, cur)
            if (fitted != null) {
                val refined = refineQuad(fitted, mergedPts, mergedCount, height, max(3, (radius * 0.6f).roundToInt()), 1)
                val coverage = (quadArea(refined) / n.toFloat()).coerceIn(0f, 1f)
                if (coverage >= minArea && coverage <= 1.001f &&
                    quadMinSide(refined) >= quadMinSide(cur) * 0.6f && !quadIsDegenerate(refined)
                ) {
                    best.quad = refined
                    best.coverage = coverage
                }
            }
        }

        // 最后在原始梯度图上把四条边吸到梯度峰（亚像素）：膨胀边缘比真实纸边外扩 2~3px，
        // 直接拿膨胀边界拟合会把四角放大约 4~5px；这一步把角点精度拉回 1px 量级。
        try {
            val snapped = snapQuadToEdges(best.quad, mag, width, height, base)
            if (snapped != null) {
                val cov = (quadArea(snapped) / n.toFloat()).coerceIn(0f, 1f)
                if (cov >= minArea * 0.8f && cov <= 1.001f && quadMinSide(snapped) >= minSideLimit * 0.9f && !quadIsDegenerate(snapped)) {
                    best.quad = snapped
                    best.coverage = cov
                    val sup = edgeSupport(mag, width, height, snapped, base)
                    best.support = sup
                    best.score = sup * 0.65f + cov * 0.35f
                }
            }
        } catch (_: Exception) {
        }

        val norm = FloatArray(8)
        for (i in 0 until 4) {
            norm[i * 2] = (best.quad[i * 2] / width).coerceIn(0f, 1f)
            norm[i * 2 + 1] = (best.quad[i * 2 + 1] / height).coerceIn(0f, 1f)
        }
        return Result(norm, best.score.coerceIn(0f, 1f), best.support.coerceIn(0f, 1f), best.coverage.coerceIn(0f, 1f), best.source)
    }

    private fun sampleMag(img: FloatArray, width: Int, height: Int, x: Float, y: Float): Float {
        if (x < 0f || y < 0f || x > width - 1f || y > height - 1f) return 0f
        val x0 = x.toInt()
        val y0 = y.toInt()
        val x1 = if (x0 + 1 < width) x0 + 1 else x0
        val y1 = if (y0 + 1 < height) y0 + 1 else y0
        val tx = x - x0
        val ty = y - y0
        val p00 = img[y0 * width + x0]
        val p10 = img[y0 * width + x1]
        val p01 = img[y1 * width + x0]
        val p11 = img[y1 * width + x1]
        val top = p00 * (1f - tx) + p10 * tx
        val bottom = p01 * (1f - tx) + p11 * tx
        return top * (1f - ty) + bottom * ty
    }

    /** 沿四边形每条边的法向在原始梯度图上找峰值点，用 TLS 拟合四条精确直线再求交（两轮：6px → 2.5px）。 */
    private fun snapQuadToEdges(quad: FloatArray, img: FloatArray, width: Int, height: Int, thr: Float): FloatArray? {
        var cur = quad.copyOf()
        val minNeed = max(6f, thr * 0.55f)
        for (iter in 0 until 2) {
            val band = if (iter == 0) 6f else 2.5f
            val lnx = FloatArray(4)
            val lny = FloatArray(4)
            val lc = FloatArray(4)
            for (s in 0 until 4) {
                val ai = s * 2
                val bi = ((s + 1) % 4) * 2
                val ax = cur[ai]
                val ay = cur[ai + 1]
                val bx = cur[bi]
                val by = cur[bi + 1]
                val dx = bx - ax
                val dy = by - ay
                val len = hypot(dx.toDouble(), dy.toDouble()).toFloat()
                if (len < 8f) return null
                val ux = dx / len
                val uy = dy / len
                val px = -uy
                val py = ux
                val steps = max(10, (len / 2.5f).roundToInt())
                var count = 0
                var sumX = 0f
                var sumY = 0f
                var sumXX = 0f
                var sumXY = 0f
                var sumYY = 0f
                for (i in 0 until steps) {
                    val t = 0.12f + 0.76f * (i + 0.5f) / steps
                    val ox = ax + dx * t
                    val oy = ay + dy * t
                    var bestOff = 0f
                    var bestV = -1f
                    var off = -band
                    while (off <= band + 1e-4f) {
                        val v = sampleMag(img, width, height, ox + px * off, oy + py * off)
                        if (v > bestV) {
                            bestV = v
                            bestOff = off
                        }
                        off += 0.5f
                    }
                    if (bestV < minNeed) continue
                    val vl = sampleMag(img, width, height, ox + px * (bestOff - 0.5f), oy + py * (bestOff - 0.5f))
                    val vr = sampleMag(img, width, height, ox + px * (bestOff + 0.5f), oy + py * (bestOff + 0.5f))
                    val denom = vl - 2f * bestV + vr
                    var sub = 0f
                    if (abs(denom) > 1e-4f) sub = (0.25f * (vl - vr) / denom).coerceIn(-0.25f, 0.25f)
                    val fx = ox + px * (bestOff + sub)
                    val fy = oy + py * (bestOff + sub)
                    count++
                    sumX += fx
                    sumY += fy
                    sumXX += fx * fx
                    sumXY += fx * fy
                    sumYY += fy * fy
                }
                if (count >= 6) {
                    val mx = sumX / count
                    val my = sumY / count
                    val vxx = sumXX - count * mx * mx
                    val vxy = sumXY - count * mx * my
                    val vyy = sumYY - count * my * my
                    if (vxx + vyy > 1e-4f) {
                        val theta = 0.5 * atan2((2f * vxy).toDouble(), (vxx - vyy).toDouble())
                        lnx[s] = (-sin(theta)).toFloat()
                        lny[s] = cos(theta).toFloat()
                        lc[s] = lnx[s] * mx + lny[s] * my
                    } else {
                        lnx[s] = px
                        lny[s] = py
                        lc[s] = px * ax + py * ay
                    }
                } else {
                    lnx[s] = px
                    lny[s] = py
                    lc[s] = px * ax + py * ay
                }
            }
            val corners = FloatArray(8)
            for (i in 0 until 4) {
                val l1 = (i + 3) % 4
                val l2 = i
                val det = lnx[l1] * lny[l2] - lny[l1] * lnx[l2]
                if (abs(det) < 1e-4f) return null
                corners[i * 2] = (lc[l1] * lny[l2] - lny[l1] * lc[l2]) / det
                corners[i * 2 + 1] = (lnx[l1] * lc[l2] - lc[l1] * lnx[l2]) / det
            }
            val ordered = orderQuad(corners) ?: return null
            if (!isConvexQuad(ordered)) return null
            if (quadMinSide(ordered) < quadMinSide(cur) * 0.55f) return null
            if (quadIsDegenerate(ordered)) return null
            cur = ordered
        }
        return cur
    }

    private fun ensure(width: Int, height: Int) {
        if (width == w && height == h) return
        w = width
        h = height
        n = width * height
        gaussTmp = FloatArray(n)
        blurred = FloatArray(n)
        mag = FloatArray(n)
        mag8 = IntArray(n)
        edgeRaw = ByteArray(n)
        maskA = ByteArray(n)
        maskB = ByteArray(n)
        dilScratch = ByteArray(n)
        labels = IntArray(n)
        stack = IntArray(n)
        comp = IntArray(n)
        boundary = IntArray(n)
        hullBuf = IntArray(n)
        edgeBuf = IntArray(n)
        houghAcc = IntArray(0)
    }

    private fun blurGray(src: ByteArray, width: Int, height: Int) {
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val xm = if (x > 0) x - 1 else 0
                val xp = if (x < width - 1) x + 1 else width - 1
                val l = (src[row + xm].toInt() and 0xFF).toFloat()
                val c = (src[row + x].toInt() and 0xFF).toFloat()
                val r = (src[row + xp].toInt() and 0xFF).toFloat()
                gaussTmp[row + x] = (l + 2f * c + r) * 0.25f
            }
        }
        for (y in 0 until height) {
            val row = y * width
            val ym = if (y > 0) (y - 1) * width else 0
            val yp = if (y < height - 1) (y + 1) * width else (height - 1) * width
            for (x in 0 until width) {
                blurred[row + x] = (gaussTmp[ym + x] + 2f * gaussTmp[row + x] + gaussTmp[yp + x]) * 0.25f
            }
        }
    }

    private fun sobel(width: Int, height: Int) {
        for (y in 0 until height) {
            val row = y * width
            val up = if (y > 0) -width else 0
            val dn = if (y < height - 1) width else 0
            for (x in 0 until width) {
                val l = if (x > 0) -1 else 0
                val r = if (x < width - 1) 1 else 0
                val p = row + x
                val tl = blurred[p + up + l]
                val tc = blurred[p + up]
                val tr = blurred[p + up + r]
                val ml = blurred[p + l]
                val mr = blurred[p + r]
                val bl = blurred[p + dn + l]
                val bc = blurred[p + dn]
                val br = blurred[p + dn + r]
                val gx = (tr + 2f * mr + br) - (tl + 2f * ml + bl)
                val gy = (bl + 2f * bc + br) - (tl + 2f * tc + tr)
                mag[p] = sqrt(gx * gx + gy * gy)
            }
        }
    }

    private fun percentileMag(ratio: Double): Float {
        var top = 0f
        for (i in 0 until n) if (mag[i] > top) top = mag[i]
        if (top <= 0f) return 0f
        Arrays.fill(pctHist, 0)
        val scale = (pctHist.size - 1) / top
        for (i in 0 until n) {
            var b = (mag[i] * scale).toInt()
            if (b < 0) b = 0 else if (b >= pctHist.size) b = pctHist.size - 1
            pctHist[b]++
        }
        val target = max(1, (n * ratio).toInt())
        var acc = 0
        for (b in pctHist.indices) {
            acc += pctHist[b]
            if (acc >= target) return (b + 1) * top / (pctHist.size - 1)
        }
        return top
    }

    private fun otsuThreshold(values: IntArray): Int {
        Arrays.fill(otsuHist, 0)
        for (i in 0 until n) otsuHist[values[i]]++
        var total = 0.0
        var sum = 0.0
        for (t in 0..255) {
            total += otsuHist[t]
            sum += t.toDouble() * otsuHist[t]
        }
        if (total <= 0.0) return 0
        var sumB = 0.0
        var wB = 0.0
        var best = -1.0
        var threshold = 0
        for (t in 0..255) {
            wB += otsuHist[t]
            if (wB == 0.0) continue
            val wF = total - wB
            if (wF == 0.0) break
            sumB += t.toDouble() * otsuHist[t]
            val mB = sumB / wB
            val mF = (sum - sumB) / wF
            val between = wB * wF * (mB - mF) * (mB - mF)
            if (between > best) {
                best = between
                threshold = t
            }
        }
        return threshold
    }

    private fun dilate(src: ByteArray, dst: ByteArray, scratch: ByteArray, width: Int, height: Int) {
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val p = row + x
                var v = src[p].toInt()
                if (v == 0 && x > 0 && src[p - 1].toInt() != 0) v = 1
                if (v == 0 && x < width - 1 && src[p + 1].toInt() != 0) v = 1
                scratch[p] = v.toByte()
            }
        }
        for (y in 0 until height) {
            val row = y * width
            val up = if (y > 0) row - width else -1
            val down = if (y < height - 1) row + width else -1
            for (x in 0 until width) {
                val p = row + x
                var v = scratch[p].toInt()
                if (v == 0 && up >= 0 && scratch[up + x].toInt() != 0) v = 1
                if (v == 0 && down >= 0 && scratch[down + x].toInt() != 0) v = 1
                dst[p] = v.toByte()
            }
        }
    }

    private fun erode(src: ByteArray, dst: ByteArray, scratch: ByteArray, width: Int, height: Int) {
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val p = row + x
                var v = src[p].toInt()
                if (v != 0 && x > 0 && src[p - 1].toInt() == 0) v = 0
                if (v != 0 && x < width - 1 && src[p + 1].toInt() == 0) v = 0
                scratch[p] = v.toByte()
            }
        }
        for (y in 0 until height) {
            val row = y * width
            val up = if (y > 0) row - width else -1
            val down = if (y < height - 1) row + width else -1
            for (x in 0 until width) {
                val p = row + x
                var v = scratch[p].toInt()
                if (v != 0 && up >= 0 && scratch[up + x].toInt() == 0) v = 0
                if (v != 0 && down >= 0 && scratch[down + x].toInt() == 0) v = 0
                dst[p] = v.toByte()
            }
        }
    }

    private fun buildEdgeMask(thr: Float) {
        for (i in 0 until n) edgeRaw[i] = if (mag[i] >= thr) 1 else 0
        dilate(edgeRaw, maskA, dilScratch, w, h)
        dilate(maskA, maskB, dilScratch, w, h)
    }

    private fun filterComponents(mask: ByteArray, width: Int, height: Int, minPixels: Int, outKeep: ByteArray) {
        Arrays.fill(outKeep, 0, n, 0)
        Arrays.fill(labels, 0, n, 0)
        for (start in 0 until n) {
            if (mask[start].toInt() == 0 || labels[start] != 0) continue
            var sp = 0
            var cp = 0
            stack[sp++] = start
            labels[start] = 1
            comp[cp++] = start
            while (sp > 0) {
                val cur = stack[--sp]
                val x = cur % width
                val y = cur / width
                if (x > 0) {
                    val k = cur - 1
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (x < width - 1) {
                    val k = cur + 1
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (y > 0) {
                    val k = cur - width
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (y < height - 1) {
                    val k = cur + width
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
            }
            if (cp >= minPixels) {
                for (i in 0 until cp) outKeep[comp[i]] = 1
            }
        }
    }

    /** 只保留最大的连通域（亮度轮廓候选用）。返回该域像素数。 */
    private fun largestComponent(mask: ByteArray, width: Int, height: Int, outKeep: ByteArray): Int {
        Arrays.fill(outKeep, 0, n, 0)
        Arrays.fill(labels, 0, n, 0)
        var bestStart = -1
        var bestCount = 0
        for (start in 0 until n) {
            if (mask[start].toInt() == 0 || labels[start] != 0) continue
            var sp = 0
            var cp = 0
            stack[sp++] = start
            labels[start] = 1
            comp[cp++] = start
            while (sp > 0) {
                val cur = stack[--sp]
                val x = cur % width
                val y = cur / width
                if (x > 0) {
                    val k = cur - 1
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (x < width - 1) {
                    val k = cur + 1
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (y > 0) {
                    val k = cur - width
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
                if (y < height - 1) {
                    val k = cur + width
                    if (mask[k].toInt() != 0 && labels[k] == 0) {
                        labels[k] = 1
                        stack[sp++] = k
                        comp[cp++] = k
                    }
                }
            }
            if (cp > bestCount) {
                bestCount = cp
                bestStart = start
            }
        }
        if (bestStart < 0) return 0
        // 重新跑一遍最优域（简单可靠，域数量不多）
        Arrays.fill(labels, 0, n, 0)
        var sp = 0
        stack[sp++] = bestStart
        labels[bestStart] = 1
        var cp = 0
        comp[cp++] = bestStart
        while (sp > 0) {
            val cur = stack[--sp]
            val x = cur % width
            val y = cur / width
            if (x > 0) {
                val k = cur - 1
                if (mask[k].toInt() != 0 && labels[k] == 0) {
                    labels[k] = 1
                    stack[sp++] = k
                    comp[cp++] = k
                }
            }
            if (x < width - 1) {
                val k = cur + 1
                if (mask[k].toInt() != 0 && labels[k] == 0) {
                    labels[k] = 1
                    stack[sp++] = k
                    comp[cp++] = k
                }
            }
            if (y > 0) {
                val k = cur - width
                if (mask[k].toInt() != 0 && labels[k] == 0) {
                    labels[k] = 1
                    stack[sp++] = k
                    comp[cp++] = k
                }
            }
            if (y < height - 1) {
                val k = cur + width
                if (mask[k].toInt() != 0 && labels[k] == 0) {
                    labels[k] = 1
                    stack[sp++] = k
                    comp[cp++] = k
                }
            }
        }
        for (i in 0 until cp) outKeep[comp[i]] = 1
        return cp
    }

    private fun collectBoundary(keep: ByteArray, width: Int, height: Int, out: IntArray): Int {
        var cnt = 0
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val p = row + x
                if (keep[p].toInt() == 0) continue
                val left = x > 0 && keep[p - 1].toInt() != 0
                val right = x < width - 1 && keep[p + 1].toInt() != 0
                val up = y > 0 && keep[p - width].toInt() != 0
                val down = y < height - 1 && keep[p + width].toInt() != 0
                if (!left || !right || !up || !down) out[cnt++] = x * height + y
            }
        }
        return cnt
    }

    private fun crossCode(a: Int, b: Int, c: Int, hh: Int): Int {
        val ax = a / hh
        val ay = a % hh
        val bx = b / hh
        val by = b % hh
        val cx = c / hh
        val cy = c % hh
        return (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
    }

    /** Andrew monotone chain；入参 pts 需按 (x, y) 升序（编码 x*H+y 的数字升序即满足）。 */
    private fun convexHull(pts: IntArray, count: Int, hh: Int, out: IntArray): Int {
        if (count < 3) {
            System.arraycopy(pts, 0, out, 0, count)
            return count
        }
        var k = 0
        for (i in 0 until count) {
            val p = pts[i]
            while (k >= 2 && crossCode(out[k - 2], out[k - 1], p, hh) <= 0) k--
            out[k++] = p
        }
        val t = k + 1
        for (i in count - 2 downTo 0) {
            val p = pts[i]
            while (k >= t && crossCode(out[k - 2], out[k - 1], p, hh) <= 0) k--
            out[k++] = p
        }
        return if (k > 0) k - 1 else 0
    }

    private fun candidatesFromBoundary(
        pts: IntArray,
        count: Int,
        width: Int,
        height: Int,
        minArea: Float,
        minSideLimit: Float,
        radius: Int,
    ): List<FloatArray> {
        if (count < 8) return emptyList()
        Arrays.sort(pts, 0, count)
        val hullCount = convexHull(pts, count, height, hullBuf)
        val starts = hullQuads(hullBuf, hullCount, height)
        val out = ArrayList<FloatArray>(2)
        for (start in starts) {
            var quad = refineQuad(start, pts, count, height, radius, 2)
            val wide = fitQuadFromLines(pts, count, width, height, quad, 0.07f)
            if (wide != null) quad = wide
            val tight = fitQuadFromLines(pts, count, width, height, quad, 0.025f)
            if (tight != null) quad = tight
            quad = refineQuad(quad, pts, count, height, radius, 2)
            val coverage = quadArea(quad) / n.toFloat()
            if (coverage < minArea || coverage > 0.97f) continue
            if (quadMinSide(quad) < minSideLimit) continue
            if (quadIsDegenerate(quad)) continue
            var dup = false
            for (q in out) {
                if (abs(q[0] - quad[0]) < 1f && abs(q[1] - quad[1]) < 1f && abs(q[4] - quad[4]) < 1f) {
                    dup = true
                    break
                }
            }
            if (!dup) out.add(quad)
        }
        return out
    }

    private fun hullQuads(hull: IntArray, count: Int, height: Int): List<FloatArray> {
        val out = ArrayList<FloatArray>(2)
        val axis = hullQuadAxis(hull, count, height)
        if (axis != null) out.add(axis)
        val diamond = hullQuadDiamond(hull, count, height)
        if (diamond != null) out.add(diamond)
        return out
    }

    /** 按 x+y / x-y 极值取四角：轴对齐或小角度旋转的纸最稳。 */
    private fun hullQuadAxis(hull: IntArray, count: Int, height: Int): FloatArray? {
        if (count < 4) return null
        var tl = -1
        var tr = -1
        var br = -1
        var bl = -1
        var minS = Float.MAX_VALUE
        var maxS = -Float.MAX_VALUE
        var minD = Float.MAX_VALUE
        var maxD = -Float.MAX_VALUE
        for (i in 0 until count) {
            val code = hull[i]
            val x = (code / height).toFloat()
            val y = (code % height).toFloat()
            val s = x + y
            val d = x - y
            if (s < minS) {
                minS = s
                tl = i
            }
            if (s > maxS) {
                maxS = s
                br = i
            }
            if (d > maxD) {
                maxD = d
                tr = i
            }
            if (d < minD) {
                minD = d
                bl = i
            }
        }
        if (tl < 0 || tr < 0 || br < 0 || bl < 0) return null
        if (tl == tr || tl == br || tl == bl || tr == br || tr == bl || br == bl) return null
        val raw = FloatArray(8)
        val ids = intArrayOf(tl, tr, br, bl)
        for (i in 0 until 4) {
            val code = hull[ids[i]]
            raw[i * 2] = (code / height).toFloat()
            raw[i * 2 + 1] = (code % height).toFloat()
        }
        val q = orderQuad(raw) ?: return null
        if (!isConvexQuad(q)) return null
        return q
    }

    /** 最远点对（对角线）+ 对角线两侧最远点：纸大幅旋转（接近菱形）时也稳。 */
    private fun hullQuadDiamond(hull: IntArray, count: Int, height: Int): FloatArray? {
        if (count < 4) return null
        val xs = FloatArray(count)
        val ys = FloatArray(count)
        for (i in 0 until count) {
            val code = hull[i]
            xs[i] = (code / height).toFloat()
            ys[i] = (code % height).toFloat()
        }
        var a = 0
        var c = 0
        var bestD = -1f
        for (i in 0 until count) {
            for (j in i + 1 until count) {
                val dx = xs[i] - xs[j]
                val dy = ys[i] - ys[j]
                val d2 = dx * dx + dy * dy
                if (d2 > bestD) {
                    bestD = d2
                    a = i
                    c = j
                }
            }
        }
        if (bestD <= 1f) return null
        val ax = xs[a]
        val ay = ys[a]
        val cx = xs[c]
        val cy = ys[c]
        val ex = cx - ax
        val ey = cy - ay
        var b = -1
        var d = -1
        var maxPos = 0f
        var maxNeg = 0f
        for (i in 0 until count) {
            if (i == a || i == c) continue
            val cross = ex * (ys[i] - ay) - ey * (xs[i] - ax)
            if (cross > maxPos) {
                maxPos = cross
                b = i
            }
            if (cross < maxNeg) {
                maxNeg = cross
                d = i
            }
        }
        if (b < 0 || d < 0) return null
        val raw = floatArrayOf(ax, ay, xs[b], ys[b], cx, cy, xs[d], ys[d])
        val q = orderQuad(raw) ?: return null
        if (!isConvexQuad(q)) return null
        return q
    }

    private fun pointSegmentDistSq(x: Float, y: Float, ax: Float, ay: Float, bx: Float, by: Float): Float {
        val vx = bx - ax
        val vy = by - ay
        val len2 = vx * vx + vy * vy
        if (len2 <= 1e-6f) {
            val dx = x - ax
            val dy = y - ay
            return dx * dx + dy * dy
        }
        var t = ((x - ax) * vx + (y - ay) * vy) / len2
        if (t < 0f) t = 0f else if (t > 1f) t = 1f
        val px = ax + t * vx
        val py = ay + t * vy
        val dx = x - px
        val dy = y - py
        return dx * dx + dy * dy
    }

    private fun fitQuadFromLines(pts: IntArray, count: Int, width: Int, height: Int, quad: FloatArray, bandScale: Float = 0.025f): FloatArray? {
        // 按「到四条边所在直线的距离」分组（允许投影略超出线段端点），而不是线段距离：
        // 纸角被阴影吃掉时初始角点会落在边上，真边上的点用线段距离会因端点截断凑不够，
        // 用无限直线距离 + 放宽的 bandScale（第一轮 0.07，第二轮收紧到 0.025）能把边线拉回真位置。
        val band = max(4f, quadMinSide(quad) * bandScale)
        val band2 = band * band
        val cnt = IntArray(4)
        val sx = FloatArray(4)
        val sy = FloatArray(4)
        val sxx = FloatArray(4)
        val sxy = FloatArray(4)
        val syy = FloatArray(4)
        for (i in 0 until count) {
            val code = pts[i]
            val x = (code / height).toFloat()
            val y = (code % height).toFloat()
            var bestSide = -1
            var bestDist = Float.MAX_VALUE
            for (s in 0 until 4) {
                val a = s * 2
                val b = ((s + 1) % 4) * 2
                val ax = quad[a]
                val ay = quad[a + 1]
                val dx = quad[b] - ax
                val dy = quad[b + 1] - ay
                val len2 = dx * dx + dy * dy
                if (len2 < 1e-3f) continue
                val vx = x - ax
                val vy = y - ay
                val t = (vx * dx + vy * dy) / len2
                if (t < -0.15f || t > 1.15f) continue
                val cross = dx * vy - dy * vx
                val d = cross * cross / len2
                if (d < bestDist) {
                    bestDist = d
                    bestSide = s
                }
            }
            if (bestSide >= 0 && bestDist <= band2) {
                cnt[bestSide]++
                sx[bestSide] += x
                sy[bestSide] += y
                sxx[bestSide] += x * x
                sxy[bestSide] += x * y
                syy[bestSide] += y * y
            }
        }
        val nx = FloatArray(4)
        val ny = FloatArray(4)
        val cc = FloatArray(4)
        for (s in 0 until 4) {
            val c = cnt[s]
            if (c < 6) return null
            val mx = sx[s] / c
            val my = sy[s] / c
            val vxx = sxx[s] - c * mx * mx
            val vxy = sxy[s] - c * mx * my
            val vyy = syy[s] - c * my * my
            if (vxx + vyy < 1e-6f) return null
            val theta = 0.5 * atan2((2f * vxy).toDouble(), (vxx - vyy).toDouble())
            nx[s] = (-sin(theta)).toFloat()
            ny[s] = cos(theta).toFloat()
            cc[s] = nx[s] * mx + ny[s] * my
        }
        val corners = FloatArray(8)
        for (i in 0 until 4) {
            val l1 = (i + 3) % 4
            val l2 = i
            val det = nx[l1] * ny[l2] - ny[l1] * nx[l2]
            if (abs(det) < 1e-5f) return null
            val x = (cc[l1] * ny[l2] - ny[l1] * cc[l2]) / det
            val y = (nx[l1] * cc[l2] - cc[l1] * nx[l2]) / det
            corners[i * 2] = x
            corners[i * 2 + 1] = y
        }
        val ordered = orderQuad(corners) ?: return null
        if (!isConvexQuad(ordered)) return null
        if (quadMinSide(ordered) < quadMinSide(quad) * 0.6f) return null
        return ordered
    }

    private fun refineQuad(quad: FloatArray, pts: IntArray, count: Int, height: Int, radius: Int, rounds: Int): FloatArray {
        val cur = quad.copyOf()
        val trial = FloatArray(8)
        val total = max(1, rounds)
        val r2 = radius * radius
        for (round in 0 until total) {
            var improved = false
            for (c in 0 until 4) {
                val bx = cur[c * 2]
                val by = cur[c * 2 + 1]
                var bestX = bx
                var bestY = by
                var bestArea = quadArea(cur)
                for (i in 0 until count) {
                    val code = pts[i]
                    val x = (code / height).toFloat()
                    val y = (code % height).toFloat()
                    val dx = x - bx
                    val dy = y - by
                    if (dx * dx + dy * dy > r2) continue
                    System.arraycopy(cur, 0, trial, 0, 8)
                    trial[c * 2] = x
                    trial[c * 2 + 1] = y
                    if (!isConvexQuad(trial)) continue
                    val area = quadArea(trial)
                    if (area > bestArea + 1e-5f) {
                        bestArea = area
                        bestX = x
                        bestY = y
                    }
                }
                if (bestX != bx || bestY != by) {
                    cur[c * 2] = bestX
                    cur[c * 2 + 1] = bestY
                    improved = true
                }
            }
            if (!improved) break
        }
        return cur
    }

    private fun edgeSupport(img: FloatArray, width: Int, height: Int, quad: FloatArray, thr: Float): Float {
        val need = max(6f, thr * 0.75f)
        var sum = 0f
        for (s in 0 until 4) {
            val ax = quad[s * 2]
            val ay = quad[s * 2 + 1]
            val b = ((s + 1) % 4) * 2
            val bx = quad[b]
            val by = quad[b + 1]
            val len = hypot((bx - ax).toDouble(), (by - ay).toDouble()).toFloat()
            val steps = (len / 3f).roundToInt().coerceIn(6, 56)
            var hit = 0
            for (i in 0 until steps) {
                val t = (i + 0.5f) / steps
                val x = (ax + (bx - ax) * t).roundToInt()
                val y = (ay + (by - ay) * t).roundToInt()
                if (x < 1 || y < 1 || x >= width - 1 || y >= height - 1) continue
                var best = 0f
                for (dy in -3..3) {
                    val yy = y + dy
                    if (yy < 0 || yy >= height) continue
                    val base = yy * width + x
                    for (dx in -3..3) {
                        val xx = x + dx
                        if (xx < 0 || xx >= width) continue
                        val v = img[base + dx]
                        if (v > best) best = v
                    }
                }
                if (best >= need) hit++
            }
            val ratio = hit.toFloat() / steps
            sum += ratio * ratio
        }
        return sum / 4f
    }

    /** 亮度前景轮廓：模糊灰度的 Otsu 阈值分割，闭运算后取最大连通域。 */
    private fun brightRegionCandidates(
        width: Int,
        height: Int,
        minArea: Float,
        minSideLimit: Float,
        radius: Int,
        invert: Boolean,
    ): List<FloatArray> {
        Arrays.fill(otsuHist, 0)
        for (i in 0 until n) {
            val v = blurred[i].roundToInt().coerceIn(0, 255)
            otsuHist[v]++
        }
        var total = 0.0
        var sum = 0.0
        for (t in 0..255) {
            total += otsuHist[t]
            sum += t.toDouble() * otsuHist[t]
        }
        var sumB = 0.0
        var wB = 0.0
        var best = -1.0
        var tO = 0
        for (t in 0..255) {
            wB += otsuHist[t]
            if (wB == 0.0) continue
            val wF = total - wB
            if (wF == 0.0) break
            sumB += t.toDouble() * otsuHist[t]
            val mB = sumB / wB
            val mF = (sum - sumB) / wF
            val between = wB * wF * (mB - mF) * (mB - mF)
            if (between > best) {
                best = between
                tO = t
            }
        }
        if (best <= 0.0) return emptyList()
        val thr = tO + 0.5f
        for (i in 0 until n) {
            val bright = blurred[i] > thr
            edgeRaw[i] = if (if (invert) !bright else bright) 1 else 0
        }
        // 形态学闭运算：膨胀 2 次 + 腐蚀 2 次，把纸面上的文字孔洞填上
        dilate(edgeRaw, maskA, dilScratch, width, height)
        dilate(maskA, maskB, dilScratch, width, height)
        erode(maskB, maskA, dilScratch, width, height)
        erode(maskA, maskB, dilScratch, width, height)
        val area = largestComponent(maskB, width, height, maskA)
        if (area < (n * minArea).toInt()) return emptyList()
        val bCount = collectBoundary(maskA, width, height, boundary)
        if (bCount < 8) return emptyList()
        return candidatesFromBoundary(boundary, bCount, width, height, minArea, minSideLimit, radius)
    }

    /** Hough 直线候选：取最强的近竖直线/近水平线，两两求交组成四边形，再按边界点精修。 */
    private fun houghBest(
        width: Int,
        height: Int,
        thr: Float,
        boundaryPts: IntArray,
        boundaryCount: Int,
        minArea: Float,
        minSideLimit: Float,
        radius: Int,
    ): FloatArray? {
        var epN = 0
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                if (mag[row + x] >= thr) edgeBuf[epN++] = x * height + y
            }
        }
        if (epN < 40) return null
        val stride = if (epN > 6000) ceil(epN / 6000.0).toInt() else 1
        val thetaN = 180
        val rhoStep = 2f
        val diag = hypot(width.toFloat(), height.toFloat())
        val rhoBins = ceil((2.0 * diag) / rhoStep).toInt() + 1
        val accSize = thetaN * rhoBins
        if (houghAcc.size < accSize) houghAcc = IntArray(accSize)
        val acc = houghAcc
        Arrays.fill(acc, 0, accSize, 0)
        val sampled = (epN + stride - 1) / stride
        for (ii in 0 until epN step stride) {
            val code = edgeBuf[ii]
            val x = (code / height).toFloat()
            val y = (code % height).toFloat()
            for (t in 0 until thetaN) {
                val rho = x * cosT[t] + y * sinT[t]
                var bin = ((rho + diag) / rhoStep + 0.5f).toInt()
                if (bin < 0) bin = 0 else if (bin >= rhoBins) bin = rhoBins - 1
                acc[t * rhoBins + bin]++
            }
        }
        val minVotes = max(14, (sampled * 0.035f).toInt())
        val peaks = ArrayList<IntArray>()
        for (t in 0 until thetaN) {
            val base = t * rhoBins
            for (b in 0 until rhoBins) {
                val v = acc[base + b]
                if (v < minVotes) continue
                var isMax = true
                for (dt in -1..1) {
                    val tt = (t + dt + thetaN) % thetaN
                    val tb = tt * rhoBins
                    for (db in -1..1) {
                        if (dt == 0 && db == 0) continue
                        val bb = b + db
                        if (bb < 0 || bb >= rhoBins) continue
                        if (acc[tb + bb] > v) {
                            isMax = false
                            break
                        }
                    }
                    if (!isMax) break
                }
                if (isMax) peaks.add(intArrayOf(t, b, v))
            }
        }
        if (peaks.size < 4) return null
        peaks.sortWith { a, b -> b[2].compareTo(a[2]) }
        val lines = ArrayList<FloatArray>() // nx, ny, c, thetaDeg
        for (p in peaks) {
            val t = p[0]
            val rho = p[1] * rhoStep - diag
            val nx = cosT[t]
            val ny = sinT[t]
            var dup = false
            for (l in lines) {
                var dt = abs(l[3] - t)
                if (dt > 90) dt = 180 - dt
                if (dt <= 6 && abs(l[2] - rho) <= 6f) {
                    dup = true
                    break
                }
            }
            if (dup) continue
            lines.add(floatArrayOf(nx, ny, rho, t.toFloat()))
            if (lines.size >= 14) break
        }
        val vs = ArrayList<FloatArray>()
        val hs = ArrayList<FloatArray>()
        for (l in lines) {
            if (abs(l[0]) > abs(l[1])) {
                if (vs.size < 5) vs.add(l)
            } else {
                if (hs.size < 5) hs.add(l)
            }
        }
        if (vs.size < 2 || hs.size < 2) return null
        var bestScore = -1f
        var bestQuad: FloatArray? = null
        val corners = FloatArray(8)
        for (i in 0 until vs.size) {
            for (j in i + 1 until vs.size) {
                for (k in 0 until hs.size) {
                    for (l in k + 1 until hs.size) {
                        val v1 = vs[i]
                        val v2 = vs[j]
                        val h1 = hs[k]
                        val h2 = hs[l]
                        if (!intersect(v1, h1, corners, 0) ||
                            !intersect(v2, h1, corners, 2) ||
                            !intersect(v2, h2, corners, 4) ||
                            !intersect(v1, h2, corners, 6)
                        ) continue
                        var inRange = true
                        for (p in 0 until 4) {
                            val x = corners[p * 2]
                            val y = corners[p * 2 + 1]
                            if (x < -width * 0.08f || x > width * 1.08f || y < -height * 0.08f || y > height * 1.08f) {
                                inRange = false
                                break
                            }
                            if (x < 0f) corners[p * 2] = 0f
                            if (x > width.toFloat()) corners[p * 2] = width.toFloat()
                            if (y < 0f) corners[p * 2 + 1] = 0f
                            if (y > height.toFloat()) corners[p * 2 + 1] = height.toFloat()
                        }
                        if (!inRange) continue
                        val q = orderQuad(corners.copyOf()) ?: continue
                        if (!isConvexQuad(q)) continue
                        val cov = quadArea(q) / n.toFloat()
                        if (cov < max(minArea, 0.22f) || cov > 0.98f) continue
                        if (quadMinSide(q) < minSideLimit) continue
                        if (quadIsDegenerate(q)) continue
                        val support = edgeSupport(mag, width, height, q, thr)
                        val score = support * 0.65f + cov.coerceIn(0f, 1f) * 0.35f
                        if (score > bestScore) {
                            bestScore = score
                            bestQuad = q
                        }
                    }
                }
            }
        }
        var quad = bestQuad ?: return null
        if (boundaryCount >= 8) {
            val fitted = fitQuadFromLines(boundaryPts, boundaryCount, width, height, quad)
            if (fitted != null) {
                val refined = refineQuad(fitted, boundaryPts, boundaryCount, height, radius, 1)
                val cov = quadArea(refined) / n.toFloat()
                if (cov >= minArea && cov <= 1.001f && quadMinSide(refined) >= minSideLimit && !quadIsDegenerate(refined)) {
                    quad = refined
                }
            }
        }
        return quad
    }

    private fun intersect(a: FloatArray, b: FloatArray, out: FloatArray, at: Int): Boolean {
        val det = a[0] * b[1] - a[1] * b[0]
        if (abs(det) < 0.08f) return false
        out[at] = (a[2] * b[1] - a[1] * b[2]) / det
        out[at + 1] = (a[0] * b[2] - a[2] * b[0]) / det
        return true
    }
}

/** 几何工具（纯函数，供检测器与单测使用）。 */
object QuadMath {
    fun orderQuad(points: FloatArray): FloatArray? {
        if (points.size < 8) return null
        var cx = 0f
        var cy = 0f
        for (i in 0 until 4) {
            cx += points[i * 2]
            cy += points[i * 2 + 1]
        }
        cx /= 4f
        cy /= 4f
        val angles = FloatArray(4)
        for (i in 0 until 4) angles[i] = atan2(points[i * 2 + 1] - cy, points[i * 2] - cx)
        val idx = intArrayOf(0, 1, 2, 3)
        for (i in 1..3) {
            val cur = idx[i]
            var j = i - 1
            while (j >= 0 && angles[idx[j]] > angles[cur]) {
                idx[j + 1] = idx[j]
                j--
            }
            idx[j + 1] = cur
        }
        var start = 0
        for (i in 1..3) {
            val a = points[idx[i] * 2] + points[idx[i] * 2 + 1]
            val b = points[idx[start] * 2] + points[idx[start] * 2 + 1]
            if (a < b) start = i
        }
        val out = FloatArray(8)
        for (i in 0 until 4) {
            val src = idx[(start + i) % 4]
            out[i * 2] = points[src * 2]
            out[i * 2 + 1] = points[src * 2 + 1]
        }
        return out
    }

    fun quadArea(q: FloatArray): Float {
        var sum = 0f
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            sum += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1]
        }
        return abs(sum) / 2f
    }

    fun quadMinSide(q: FloatArray): Float {
        var minSide = Float.MAX_VALUE
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            val dx = q[j * 2] - q[i * 2]
            val dy = q[j * 2 + 1] - q[i * 2 + 1]
            val d = hypot(dx.toDouble(), dy.toDouble()).toFloat()
            if (d < minSide) minSide = d
        }
        return minSide
    }

    fun isConvexQuad(q: FloatArray): Boolean {
        var sign = 0
        for (i in 0 until 4) {
            val a = i * 2
            val b = ((i + 1) % 4) * 2
            val c = ((i + 2) % 4) * 2
            val cross = (q[b] - q[a]) * (q[c + 1] - q[b + 1]) - (q[b + 1] - q[a + 1]) * (q[c] - q[b])
            if (abs(cross) < 1e-6f) return false
            val s = if (cross > 0f) 1 else -1
            if (sign == 0) sign = s else if (s != sign) return false
        }
        return sign != 0
    }

    fun quadIsDegenerate(q: FloatArray): Boolean {
        if (!isConvexQuad(q)) return true
        val ref = quadMinSide(q) * quadMinSide(q)
        if (!(ref > 0f)) return true
        for (i in 0 until 4) {
            val a = i * 2
            val b = ((i + 1) % 4) * 2
            val c = ((i + 2) % 4) * 2
            val cross = abs((q[b] - q[a]) * (q[c + 1] - q[b + 1]) - (q[b + 1] - q[a + 1]) * (q[c] - q[b]))
            if (cross < ref * 0.06f) return true
        }
        return false
    }

    /** 归一化四边形的交并比（用于时序稳定判断）。 */
    fun quadIoU(a: FloatArray, b: FloatArray): Float {
        val qa = orderQuad(a) ?: return 0f
        val qb = orderQuad(b) ?: return 0f
        val inter = abs(clipPolygonArea(qa, qb))
        val union = quadArea(qa) + quadArea(qb) - inter
        return if (union > 1e-6f) (inter / union).coerceIn(0f, 1f) else 0f
    }

    private fun clipPolygonArea(subject: FloatArray, clip: FloatArray): Float {
        var poly = ArrayList<Float>()
        for (i in 0 until 4) {
            poly.add(subject[i * 2])
            poly.add(subject[i * 2 + 1])
        }
        // 保证裁剪多边形方向一致：用面积符号判断，统一成逆时针
        val clipArea = signedArea(clip)
        for (i in 0 until 4) {
            if (poly.isEmpty()) return 0f
            val ax = clip[i * 2]
            val ay = clip[i * 2 + 1]
            val bx = clip[((i + 1) % 4) * 2]
            val by = clip[((i + 1) % 4) * 2 + 1]
            val out = ArrayList<Float>()
            val m = poly.size / 2
            for (j in 0 until m) {
                val px = poly[j * 2]
                val py = poly[j * 2 + 1]
                val qx = poly[((j + 1) % m) * 2]
                val qy = poly[((j + 1) % m) * 2 + 1]
                val pIn = if (clipArea >= 0f) {
                    (bx - ax) * (py - ay) - (by - ay) * (px - ax) >= 0f
                } else {
                    (bx - ax) * (py - ay) - (by - ay) * (px - ax) <= 0f
                }
                val qIn = if (clipArea >= 0f) {
                    (bx - ax) * (qy - ay) - (by - ay) * (qx - ax) >= 0f
                } else {
                    (bx - ax) * (qy - ay) - (by - ay) * (qx - ax) <= 0f
                }
                if (pIn) {
                    out.add(px)
                    out.add(py)
                }
                if (pIn != qIn) {
                    val dx = qx - px
                    val dy = qy - py
                    val ex = bx - ax
                    val ey = by - ay
                    val den = dx * ey - dy * ex
                    if (abs(den) > 1e-9f) {
                        val t = ((ax - px) * ey - (ay - py) * ex) / den
                        out.add(px + t * dx)
                        out.add(py + t * dy)
                    }
                }
            }
            poly = out
        }
        if (poly.size < 6) return 0f
        var sum = 0f
        val m = poly.size / 2
        for (i in 0 until m) {
            val j = (i + 1) % m
            sum += poly[i * 2] * poly[j * 2 + 1] - poly[j * 2] * poly[i * 2 + 1]
        }
        return sum / 2f
    }

    private fun signedArea(q: FloatArray): Float {
        var sum = 0f
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            sum += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1]
        }
        return sum / 2f
    }

    fun isConvex(q: FloatArray): Boolean = isConvexQuad(q)

    fun smoothQuad(a: FloatArray, b: FloatArray, weightB: Float): FloatArray {
        val out = FloatArray(8)
        for (i in 0 until 8) out[i] = a[i] * (1f - weightB) + b[i] * weightB
        return out
    }

    fun transformSensorToUpright(quad: FloatArray, rotationDegrees: Int): FloatArray? {
        val out = FloatArray(8)
        val rot = ((rotationDegrees % 360) + 360) % 360
        for (i in 0 until 4) {
            val u = quad[i * 2]
            val v = quad[i * 2 + 1]
            when (rot) {
                90 -> {
                    out[i * 2] = 1f - v
                    out[i * 2 + 1] = u
                }
                180 -> {
                    out[i * 2] = 1f - u
                    out[i * 2 + 1] = 1f - v
                }
                270 -> {
                    out[i * 2] = v
                    out[i * 2 + 1] = 1f - u
                }
                else -> {
                    out[i * 2] = u
                    out[i * 2 + 1] = v
                }
            }
        }
        return orderQuad(out)
    }
}

/**
 * 实时取景的四边形时序稳定器：
 * - 相邻帧 IoU 高时做指数平滑，压住逐帧 ±1~2px 的抖动；
 * - 画面突变（IoU 低）先挂起，连续两帧一致才切换，避免手抖/遮挡时框乱跳；
 * - 短暂丢失（< holdMs）保持上一帧，超过才清空。
 */
class QuadStabilizer(
    private val alpha: Float = 0.55f,
    private val holdMs: Long = 900L,
    private val resetIou: Float = 0.5f,
) {
    private var current: FloatArray? = null
    private var lastSeen = 0L
    private var pending: FloatArray? = null
    private var pendingCount = 0

    fun reset() {
        current = null
        lastSeen = 0L
        pending = null
        pendingCount = 0
    }

    fun update(raw: FloatArray?, now: Long): FloatArray? {
        if (raw == null) {
            pending = null
            pendingCount = 0
            val cur = current
            if (cur != null && now - lastSeen > holdMs) {
                current = null
                return null
            }
            return cur?.copyOf()
        }
        val cur = current
        if (cur == null) {
            current = raw.copyOf()
            lastSeen = now
            pending = null
            pendingCount = 0
            return current?.copyOf()
        }
        val iou = QuadMath.quadIoU(cur, raw)
        if (iou >= resetIou) {
            val next = QuadMath.orderQuad(QuadMath.smoothQuad(cur, raw, alpha))
            if (next != null && QuadMath.isConvexQuad(next) && !QuadMath.quadIsDegenerate(next)) {
                current = next
            }
            pending = null
            pendingCount = 0
        } else {
            val p = pending
            if (p != null && QuadMath.quadIoU(p, raw) >= 0.6f) {
                pendingCount++
            } else {
                pending = raw.copyOf()
                pendingCount = 1
            }
            if (pendingCount >= 2) {
                val next = QuadMath.orderQuad(raw)
                if (next != null && QuadMath.isConvexQuad(next) && !QuadMath.quadIsDegenerate(next)) {
                    current = next
                }
                pending = null
                pendingCount = 0
            }
        }
        lastSeen = now
        return current?.copyOf()
    }
}
