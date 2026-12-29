package app.swapped

import app.api.PictureCode
import app.api.ShowPicture
import app.api.StoryCode

/** A text type is made by its constructor alone, and is no String nor another text type. */
internal fun swapped(text: String, picture: PictureCode, story: StoryCode): List<Any> {
    val ofAString = ShowPicture.Input(picture = text)
    val ofAnother = ShowPicture.Input(picture = story)
    val read: String = picture
    return listOf(ofAString, ofAnother, read, picture == story)
}
