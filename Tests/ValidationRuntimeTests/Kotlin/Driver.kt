// Command-line driver for the generated Kotlin validation rules of this fixture.
//
// It reads one request per line from standard input and prints one response line per request.
// Values travel as space-separated lowercase hexadecimal code points, so characters that do not
// survive line-oriented I/O (CR, U+0085, U+2028, astral characters) are exact. An empty value is
// an empty list of code points.
//
//   validate <field> <hex...>   ->  ok <hex...>   |   fail <Failure.rawValue>
//   normalized <field> <hex...> ->  norm <hex...>
//   constants <field>           ->  field=<key> normalize=[<rawValue>,...] min=<n> max=<n|none> unit=<rawValue|none> pattern=<hex...|none>
//   enums                       ->  failure=<rawValues> lengthUnit=<rawValues> normalization=<rawValues>
//   equality                    ->  rebuiltEqual=<bool> hashEqual=<bool> changedDiffers=<bool> distinctDiffer=<bool> setSize=<n>

import driftless.runtime.RuntimeFixture

private typealias Rule = RuntimeFixture.Validation.Rule

/** Every field key of `validation.yml` and the generated rule it names (`docs/validation.md`, "Naming"). */
private val rules: Map<String, Rule> = mapOf(
    "bare" to RuntimeFixture.Validation.bare,
    "norm.trim" to RuntimeFixture.Validation.Norm.trim,
    "norm.trimNewlines" to RuntimeFixture.Validation.Norm.trimNewlines,
    "norm.lowercase" to RuntimeFixture.Validation.Norm.lowercase,
    "norm.repeated" to RuntimeFixture.Validation.Norm.repeated,
    "unit.grapheme" to RuntimeFixture.Validation.Unit.grapheme,
    "unit.codePoint" to RuntimeFixture.Validation.Unit.codePoint,
    "unit.utf16" to RuntimeFixture.Validation.Unit.utf16,
    "bounds.both" to RuntimeFixture.Validation.Bounds.both,
    "bounds.minOnly" to RuntimeFixture.Validation.Bounds.minOnly,
    "bounds.maxOnly" to RuntimeFixture.Validation.Bounds.maxOnly,
    "bounds.zeroMax" to RuntimeFixture.Validation.Bounds.zeroMax,
    "bounds.zeroMin" to RuntimeFixture.Validation.Bounds.zeroMin,
    "pattern.slug" to RuntimeFixture.Validation.Pattern.slug,
    "pattern.alternation" to RuntimeFixture.Validation.Pattern.alternation,
    "pattern.literalDot" to RuntimeFixture.Validation.Pattern.literalDot,
    "pattern.dollar" to RuntimeFixture.Validation.Pattern.dollar,
    "pattern.twoNotX" to RuntimeFixture.Validation.Pattern.twoNotX,
    "pattern.precomposed" to RuntimeFixture.Validation.Pattern.precomposed,
    "pattern.lookahead" to RuntimeFixture.Validation.Pattern.lookahead,
    "pattern.lazy" to RuntimeFixture.Validation.Pattern.lazy,
    "pattern.counted" to RuntimeFixture.Validation.Pattern.counted,
    "combo.code" to RuntimeFixture.Validation.Combo.code,
    "lower.handle" to RuntimeFixture.Validation.Lower.handle,
)

private fun decode(tokens: List<String>): String {
    val builder = StringBuilder()
    for (token in tokens) {
        builder.appendCodePoint(token.toInt(16))
    }
    return builder.toString()
}

private fun encode(text: String): String {
    val tokens = ArrayList<String>()
    var index = 0
    while (index < text.length) {
        val codePoint = text.codePointAt(index)
        tokens.add(codePoint.toString(16))
        index += Character.charCount(codePoint)
    }
    return tokens.joinToString(" ")
}

private fun withPayload(prefix: String, payload: String): String = if (payload.isEmpty()) prefix else "$prefix $payload"

private fun constants(key: String, rule: Rule): String {
    val normalize = rule.normalize.joinToString(",") { it.rawValue }
    val maxLength = rule.maxLength?.toString() ?: "none"
    val unit = rule.lengthUnit?.rawValue ?: "none"
    val pattern = rule.pattern?.let { encode(it) } ?: "none"
    return "field=${rule.field} normalize=[$normalize] min=${rule.minLength} max=$maxLength unit=$unit pattern=$pattern"
}

private fun enums(): String {
    val failure = RuntimeFixture.Validation.Failure.entries.joinToString(",") { it.rawValue }
    val lengthUnit = RuntimeFixture.Validation.LengthUnit.entries.joinToString(",") { it.rawValue }
    val normalization = RuntimeFixture.Validation.Normalization.entries.joinToString(",") { it.rawValue }
    return "failure=$failure lengthUnit=$lengthUnit normalization=$normalization"
}

private fun equality(): String {
    val slug = RuntimeFixture.Validation.Pattern.slug
    // Force the lazily compiled pattern of one side: it must not take part in equals or hashCode.
    slug.validate("abc")
    val rebuilt = Rule(
        field = slug.field,
        normalize = slug.normalize,
        minLength = slug.minLength,
        maxLength = slug.maxLength,
        lengthUnit = slug.lengthUnit,
        pattern = slug.pattern,
    )
    val changed = slug.copy(maxLength = 11)
    val trim = RuntimeFixture.Validation.Norm.trim
    val distinct = trim != RuntimeFixture.Validation.Norm.trimNewlines
    val setSize = setOf(RuntimeFixture.Validation.bare, RuntimeFixture.Validation.bare, rebuilt, slug).size
    return "rebuiltEqual=${rebuilt == slug} hashEqual=${rebuilt.hashCode() == slug.hashCode()} " +
        "changedDiffers=${changed != slug} distinctDiffer=$distinct setSize=$setSize"
}

private fun answer(line: String): String {
    val parts = line.split(' ')
    val operation = parts[0]
    if (operation == "enums") {
        return enums()
    }
    if (operation == "equality") {
        return equality()
    }
    val key = parts.getOrNull(1) ?: return "error missing field"
    val rule = rules[key] ?: return "error unknown field $key"
    val value = decode(parts.drop(2))
    return when (operation) {
        "validate" -> when (val result = rule.validate(value)) {
            is RuntimeFixture.Validation.ValidationResult.Ok -> withPayload("ok", encode(result.value))
            is RuntimeFixture.Validation.ValidationResult.Invalid -> "fail ${result.reason.rawValue}"
        }
        "normalized" -> withPayload("norm", encode(rule.normalized(value)))
        "constants" -> constants(key, rule)
        else -> "error unknown operation $operation"
    }
}

fun main() {
    val output = StringBuilder()
    System.`in`.bufferedReader(Charsets.UTF_8).forEachLine { line ->
        if (line.isNotEmpty()) {
            output.append(answer(line)).append('\n')
        }
    }
    print(output)
    System.out.flush()
}
