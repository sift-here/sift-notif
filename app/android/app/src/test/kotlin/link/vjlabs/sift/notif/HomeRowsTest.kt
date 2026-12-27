package link.vjlabs.sift.notif

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The home list, from made-up counts. */
class HomeRowsTest {
  private var nextId = 1L

  private fun cell(
    label: String, time: Long, count: Long = 1, offers: Long = 0, posts: Long = 0, quiet: Boolean = true,
    chat: String = "",
  ) = HomeCell(
    pkg = "com.example.${label.lowercase()}", label = label, chat = chat, today = true, quiet = quiet, count = count,
    offers = offers, posts = posts, lastTime = time, id = nextId++, title = label, text = "newest of $label",
    silent = false,
  )

  @Test fun shopsWithOnlyOffersAreOneRow() {
    val rows = homeRows(
      listOf(cell("Dresso", 10, 5, offers = 5), cell("Tiffo", 30, 9, offers = 9), cell("Bazaro", 20, 8, offers = 8)),
    )
    assertEquals(1, rows.size)
    assertEquals(listOf("Tiffo", "Bazaro", "Dresso"), rows[0].shops)
    assertEquals(listOf("com.example.tiffo", "com.example.bazaro", "com.example.dresso"), rows[0].pkgs)
    assertEquals(22L, rows[0].cell.count)
    assertEquals(22L, rows[0].cell.offers)
    assertEquals("newest of Tiffo", rows[0].cell.text)
    assertEquals(30L, rows[0].cell.lastTime)
  }

  @Test fun oneShopKeepsItsOwnRow() {
    val rows = homeRows(listOf(cell("Lipora", 10, 1, offers = 1)))
    assertEquals(1, rows.size)
    assertTrue(rows[0].shops.isEmpty())
    assertEquals("Lipora", rows[0].cell.label)
  }

  @Test fun anAppWithPostsTooStaysAlone() {
    val rows = homeRows(
      listOf(cell("Photogram", 40, 11, offers = 2, posts = 9), cell("Dresso", 10, 1, offers = 1), cell("Lipora", 20, 2, offers = 2)),
    )
    assertEquals(listOf("Photogram", "Lipora"), rows.map { it.cell.label })
    assertEquals(listOf("Lipora", "Dresso"), rows[1].shops)
    // The app that also had posts is not in the list the row opens.
    assertEquals(listOf("com.example.lipora", "com.example.dresso"), rows[1].pkgs)
  }

  @Test fun aChatIsItsOwnRowEvenWhenItIsAnOffer() {
    val rows = homeRows(
      listOf(
        cell("Chat", 40, 1, offers = 1, chat = "Sample Sweets"), cell("Chat", 30, 1, offers = 1, chat = "Tiffin"),
        cell("Dresso", 10, 1, offers = 1),
      ),
    )
    assertEquals(listOf("Sample Sweets", "Tiffin", ""), rows.map { it.cell.chat })
    assertTrue(rows.all { it.shops.isEmpty() })
  }

  @Test fun whatRangIsNeverJoined() {
    val rows = homeRows(
      listOf(cell("Dresso", 10, 1, offers = 1, quiet = false), cell("Lipora", 20, 1, offers = 1, quiet = false)),
    )
    assertEquals(listOf("Lipora", "Dresso"), rows.map { it.cell.label })
  }

  @Test fun theRowsAddUpToTheCount() {
    val cells = listOf(
      cell("Dresso", 10, 5, offers = 5), cell("Lipora", 11, 1, offers = 1), cell("Photogram", 12, 9, posts = 9),
      cell("Bank", 13, 1), cell("Chat", 14, 2, offers = 2, chat = "Sweets"),
    )
    assertEquals(cells.sumOf { it.count }, homeRows(cells).sumOf { it.cell.count })
  }

  @Test fun nothingGivesNothing() = assertTrue(homeRows(emptyList()).isEmpty())
}
