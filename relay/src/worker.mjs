import module from "../build/managed.wasm";
import files from "../build/assets.mjs";
import { installTable } from "./table.mjs";

installTable(module, files);
export { default, RelayRoom, ManagedHouseRoom } from "./index.mjs";
