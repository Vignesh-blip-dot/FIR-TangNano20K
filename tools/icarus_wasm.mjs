// Node 22+. All design files and simulations stay on the local machine.
import {createHash} from "node:crypto";
import fs from "node:fs/promises";
import path from "node:path";
import {pathToFileURL} from "node:url";

const build = process.cwd();
const root = path.resolve(build, "../..");
const cache = path.join(build, "icarus");
await fs.mkdir(cache, {recursive: true});
const commit = "3006b77269aede691484a541d8673e8d2201ea0a";
const hashes = {
    "ivl.js": "a2f56ba8611135d43971053605fb013550dc30d1671e9808a7f82ab02838e915",
    "ivl.wasm": "8e909e2d9c7e7ee7a59c25694fa923eae3d60b78993b6e42cc2f53701dc42cea",
    "vvp.js": "7bb3762198fb5297726bdd0714b4bcc2ac09d99122deefba544d45c6beaebb05",
    "vvp.wasm": "c38bf14a399b66a226fecc90285f35f465eeb759bf37aee59f6aed9cb7e948bd",
};
for (const [name, hash] of Object.entries(hashes)) {
    const local = path.join(cache, name.replace(/\.js$/, ".mjs"));
    let bytes;
    try { bytes = await fs.readFile(local); }
    catch (error) {
        if (error.code !== "ENOENT") throw error;
        const response = await fetch(`https://raw.githubusercontent.com/senolgulgonul/verisim/${commit}/${name}`);
        if (!response.ok) throw Error(`Could not retrieve ${name}: ${response.status}`);
        bytes = Buffer.from(await response.arrayBuffer());
    }
    if (createHash("sha256").update(bytes).digest("hex") !== hash)
        throw Error(`Unexpected contents for ${name}`);
    await fs.writeFile(local, bytes);
}
async function engine(name) {
    const {default: init} = await import(pathToFileURL(path.join(cache, name + ".mjs")).href);
    return init({wasmBinary: await fs.readFile(path.join(cache, name + ".wasm"))});
}
const rtl = path.join(root, "rtl");
const files = (await fs.readdir(rtl)).filter(f => f.endsWith(".v")).sort().map(f => path.join(rtl,f));
files.push(path.join(root, "sim", "testbench.sv"));
const sources = await Promise.all(files.map(f => fs.readFile(f, "utf8")));
const compiler = await engine("ivl");
compiler.FS.writeFile("/src.v", sources.join("\n"));
compiler.FS.writeFile("/ivl.conf", [
    "basedir:/", "module:system.vpi", "generation:2012", "generation:no-specify", "out:/out.vvp",
    "iwidth:32", "widthcap:65536", "root:testbench", "functor:cprop",
    "functor:nodangle", "flag:DLL=vvp.tgt", "",
].join("\n"));
compiler.callMain(["-C/ivl.conf","--","/src.v"]);
const simulator = await engine("vvp");
simulator.FS.writeFile("/sim.vvp", compiler.FS.readFile("/out.vvp"));
for (const file of ["core.txt", "serial.hex"])
    simulator.FS.writeFile("/" + file, await fs.readFile(path.join(build, file)));
simulator.callMain(["/sim.vvp"]);

