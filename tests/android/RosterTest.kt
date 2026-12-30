package iq.sijil.common
fun main(){
    val r=MeetingRoster()
    val initial=mapOf("a" to "حسين علي","b" to "ماهر محمد")
    check(r.update("b",initial).names==listOf("ماهر محمد"))
    check(r.update("b",initial).names.isEmpty())
    val three=initial+("c" to "ماهر محمد")
    check(r.update("b",three).names==listOf("ماهر محمد"))
    val swapped=r.update("b",three-"c"+("d" to "زيد كامل"))
    check(swapped.left&&swapped.names==listOf("زيد كامل"))
    val leave=r.update("b",initial)
    check(leave.left&&leave.names.isEmpty())
    r.clear()
    check(r.update("a",initial).names==listOf("حسين علي"))
    check(r.update("a",initial+mapOf("x" to "أسامة محمد سالم","y" to "عامر")).names==listOf("أسامة محمد سالم","عامر"))
    println("Meeting roster arrival, duplicate names, leave, rejoin and reset verified")
}
