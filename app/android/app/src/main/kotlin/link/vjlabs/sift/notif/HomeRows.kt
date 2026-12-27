package link.vjlabs.sift.notif

/**
 * One counted cell of the home list: an app's, or one chat's, notifications of one day part (today, or the
 * days before) that were kept quiet, or that weren't. [id], [title], [text], [lastTime] and [silent] are its newest's.
 */
data class HomeCell(
  val pkg: String,
  val label: String,
  /** The conversation it belongs to; "" when it isn't a chat. */
  val chat: String,
  val today: Boolean,
  val quiet: Boolean,
  val count: Long,
  /** Of [count], typed Offer and Post. */
  val offers: Long,
  val posts: Long,
  val lastTime: Long,
  val id: Long,
  val title: String,
  val text: String,
  val silent: Boolean,
)

/** One row of the home list: a [cell] as it is, or shops joined into one: their names in [shops], apps in [pkgs]. */
data class HomeRow(val cell: HomeCell, val shops: List<String> = emptyList(), val pkgs: List<String> = emptyList())

/**
 * The home list from its cells, newest first. Pure. A chat is a row, an app is a row; two or more apps that
 * only had offers kept quiet are one row together, so ten shops don't push out what matters.
 */
fun homeRows(cells: List<HomeCell>): List<HomeRow> {
  val (shops, rest) = cells.partition { it.quiet && it.chat.isEmpty() && it.offers == it.count }
  val joined = if (shops.size < 2) shops.map { HomeRow(it) } else {
    val byTime = shops.sortedWith(NEWEST)
    listOf(
      HomeRow(
        byTime.first().copy(count = shops.sumOf { it.count }, offers = shops.sumOf { it.offers }),
        shops = byTime.map { it.label },
        pkgs = byTime.map { it.pkg },
      ),
    )
  }
  return (joined + rest.map { HomeRow(it) }).sortedWith { a, b -> NEWEST.compare(a.cell, b.cell) }
}

private val NEWEST = compareByDescending<HomeCell> { it.lastTime }.thenByDescending { it.id }
