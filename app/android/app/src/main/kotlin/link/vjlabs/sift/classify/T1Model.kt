package link.vjlabs.sift.classify

import java.io.BufferedReader
import java.io.Reader
import java.util.Locale
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.sqrt

/** Result of the letter-pattern model; [margin] = top score minus second. */
data class T1Result(val cls: String, val margin: Double)

/**
 * The same sums as scikit-learn's: char_wb 2-5 n-gram TF-IDF
 * (sublinear tf, L2) + logistic regression + 3 context weights. Pure Kotlin, no Android imports.
 *
 * The file is not part of this project: a model learned from someone's notifications holds pieces of their words.
 * [load] reads tab-separated text: the class names, the 3 biases, how many n-grams, then a line for each (the n-gram,
 * its idf, 3 weights), and last 3 lines of 3 weights for the time of day (sine, cosine) and the weekend.
 */
class T1Model private constructor(
  private val index: HashMap<String, Int>,
  private val idf: DoubleArray,
  private val w: DoubleArray, // [n-gram * 3 + class]
  private val ctxW: DoubleArray, // [feature * 3 + class]
  private val bias: DoubleArray,
) {
  val size: Int get() = idf.size

  fun predict(app: String, title: String, text: String, hour: Int, weekend: Boolean): T1Result {
    val doc = cut("$app | $title | $text", MAX_CP).lowercase(Locale.ROOT)
    val tf = HashMap<Int, Int>()
    for (word in WS.split(doc.trim())) {
      if (word.isEmpty()) continue
      val cp = toCodePoints(" $word ")
      for (n in 2..5) {
        var off = 0
        add(tf, cp, off, n)
        while (off + n < cp.size) {
          off++
          add(tf, cp, off, n)
        }
        if (off == 0) break // a short word counts once, as in sklearn
      }
    }
    var norm = 0.0
    val x = HashMap<Int, Double>(tf.size * 2)
    for ((k, c) in tf) {
      val v = (1 + ln(c.toDouble())) * idf[k]
      x[k] = v
      norm += v * v
    }
    norm = sqrt(norm)
    val s = bias.clone()
    for ((k, xv) in x) {
      val v = if (norm > 0) xv / norm else 0.0
      for (c in 0 until 3) s[c] += w[k * 3 + c] * v
    }
    val ctx = doubleArrayOf(sin(2 * PI * hour / 24), cos(2 * PI * hour / 24), if (weekend) 1.0 else 0.0)
    for (j in 0 until 3) for (c in 0 until 3) s[c] += ctxW[j * 3 + c] * ctx[j]
    var best = 0
    for (c in 1 until 3) if (s[c] > s[best]) best = c
    var second = if (best == 0) 1 else 0
    for (c in 0 until 3) if (c != best && s[c] > s[second]) second = c
    return T1Result(CLASSES[best], s[best] - s[second])
  }

  private fun add(tf: HashMap<Int, Int>, cp: IntArray, off: Int, nIn: Int) {
    var n = nIn
    if (off + n > cp.size) {
      if (off != 0) return
      n = cp.size // a short word is clipped, as Python slicing does
    }
    val k = index[slice(cp, off, n)] ?: return
    tf[k] = (tf[k] ?: 0) + 1
  }

  companion object {
    private val CLASSES = arrayOf("important", "later", "noise")
    private const val MAX_CP = 600
    // Android's regex is Unicode-aware already and rejects UNICODE_CHARACTER_CLASS.
    private val WS = Regex("\\s+")

    fun load(reader: Reader): T1Model {
      val r = if (reader is BufferedReader) reader else BufferedReader(reader, 1 shl 16)
      r.readLine() // class names
      val b = r.readLine().split("\t")
      val bias = DoubleArray(3) { b[it].toDouble() }
      val n = r.readLine().trim().toInt()
      val index = HashMap<String, Int>(n * 2)
      val idf = DoubleArray(n)
      val w = DoubleArray(n * 3)
      for (k in 0 until n) {
        val p = r.readLine().split("\t")
        index[unesc(p[0])] = k
        idf[k] = p[1].toDouble()
        for (c in 0 until 3) w[k * 3 + c] = p[2 + c].toDouble()
      }
      val ctxW = DoubleArray(9)
      for (j in 0 until 3) {
        val p = r.readLine().split("\t")
        for (c in 0 until 3) ctxW[j * 3 + c] = p[c].toDouble()
      }
      return T1Model(index, idf, w, ctxW, bias)
    }

    private fun toCodePoints(s: String): IntArray {
      val out = IntArray(s.codePointCount(0, s.length))
      var i = 0
      var k = 0
      while (i < s.length) {
        val c = s.codePointAt(i)
        out[k++] = c
        i += Character.charCount(c)
      }
      return out
    }

    private fun slice(cp: IntArray, off: Int, n: Int): String {
      val sb = StringBuilder(n * 2)
      for (i in off until off + n) sb.appendCodePoint(cp[i])
      return sb.toString()
    }

    private fun cut(s: String, maxCodePoints: Int): String {
      val n = s.codePointCount(0, s.length)
      return if (n <= maxCodePoints) s else s.substring(0, s.offsetByCodePoints(0, maxCodePoints))
    }

    private fun unesc(s: String): String {
      val o = StringBuilder(s.length)
      var i = 0
      while (i < s.length) {
        val ch = s[i]
        if (ch == '\\' && i + 1 < s.length) {
          val nx = s[++i]
          o.append(if (nx == 't') '\t' else if (nx == 'n') '\n' else nx)
        } else {
          o.append(ch)
        }
        i++
      }
      return o.toString()
    }
  }
}
