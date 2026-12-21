// Uses the generated blog accessors the way application code does (docs/generated-output.md, "Using the accessors").

import com.example.blog.Schema

internal fun blogUsage(): List<String> = listOf(
    Schema.Users.Bookmarks.Field.postId,
    Schema.Users.documentPath(userId = "u"),
    Schema.SQL.Main.Comments.Column.postId,
)

public fun main() {
    for (line in blogUsage()) {
        println(line)
    }
}
