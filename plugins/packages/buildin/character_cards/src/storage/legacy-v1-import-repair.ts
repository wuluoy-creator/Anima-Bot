import type { Storage } from "../../../../../types/v201/storage";
import type { CharacterStorage } from "./preferences";
import { assertObject } from "../validation";
import { clone } from "./records";

type Document = Record<string, Storage.Value>;

/** Releases completed legacy v1 imports from the retired conversion gate without reading memory records. */
export async function finishLegacyV1Import(storage: CharacterStorage): Promise<void> {
  const source = (await storage.metadata.data()).get<Document>("state");
  if (source === undefined || source.legacyImportPending !== true) return;
  if (source.migrationStatus === "writing") throw new Error("legacy v1 import is still writing");
  if (typeof source.migrationSource !== "string" || !source.migrationSource.startsWith("legacy-v1:"))
    throw new Error("Unsupported retired character migration; import the legacy v1 snapshot directly");
  await storage.metadata.edit(preferences => {
    const current = preferences.get<Document>("state");
    assertObject(current, "legacy v1 import metadata");
    if (current.migrationSource !== source.migrationSource || current.migrationStatus === "writing")
      throw new Error("legacy v1 import changed during completion");
    const repaired = clone(current);
    delete repaired.legacyImportPending;
    preferences.set("state", repaired);
  });
}
