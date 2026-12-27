package iq.sijil.common
fun main() {
    val link = "https://test.invalid/worker#" + "a5".repeat(24)
    val side = WorkerQr.side
    val pixels = WorkerQr.pixels(link)
    check(WorkerQr.decode(side, side, pixels) == link)
    println("full OK")
    val reduced = IntArray(256 * 256) { pixels[(it % 256) * side * 3 + (255 - it / 256) * 3] }
    check(WorkerQr.decode(256, 256, reduced) == link)
    check(runCatching { WorkerQr.decode(256, 256, IntArray(256)) }.isFailure)
    println("QR roundtrip OK")
}
