import App

/// A text type is made by its init alone, and is no String nor another text type.
func swapped(text: String, picture: API.PictureCode, story: API.StoryCode) {
  _ = API.ShowPicture.Input(picture: text)
  _ = API.ShowPicture.Input(picture: "p")
  _ = API.ShowPicture.Input(picture: story)
  let read: String = picture
  _ = picture == story
}
