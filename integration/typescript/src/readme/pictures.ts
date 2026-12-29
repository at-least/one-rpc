import { PictureCode } from "./api/API.generated.ts";

export function pictureFile(stored: string): string {
  const picture = PictureCode(stored);
  const file = `pictures/${picture}.jpg`;
  return file;
}
