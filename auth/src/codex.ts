import { spawn, ChildProcess } from "child_process";
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync } from "fs";
import { createInterface } from "readline";
import { adminPath } from "./common";

// ChatGPT subscription of the AI page: login with a device code. "codex app-server" gives a link and a code, the user enters
// the code on any device, then Codex writes auth.json. Its base64 is the key "codex" of _ai_.json, used by codexRun() of
// _core_/ai/aiEngine.inc. Each box has its own login: a login shared with a computer breaks when one of them refreshes it

//Variables
const CODEX = "/usr/local/bin/codex";
// CODEX_HOME of a login (0700), only for its duration
const loginParent = adminPath + "_core_/";
const loginPrefix = "tmp-codexlogin-";
// CODEX_HOME of codexRun(), created by www-data with rwx for the group
const runPath = adminPath + "_core_/tmp-ai/codex/";
// The code itself expires after 15 minutes
const TIMEOUT = 15 * 60 * 1000;
const TIMEOUT_CODE = 20 * 1000;

interface CodexState {
	status: "none" | "starting" | "pending" | "success" | "error";
	url?: string;
	code?: string;
	error?: string;
}

let state: CodexState = { status:"none" };
let child: ChildProcess | null = null;
let timer: NodeJS.Timeout | null = null;

//Functions
export function codexStatus(): CodexState {
	return state;
}

// Credentials of the finished logins, also those left by a crash
function clean() {
	try {
		for (const name of readdirSync(loginParent))
			if (name.startsWith(loginPrefix))
				rmSync(loginParent + name, { recursive:true, force:true, maxRetries:3 });
	} catch (e) {
		console.error("codex.ts: clean", e);
	}
}

// End of the login, whatever the result. The folder is removed once the process has exited
function finish(result: CodexState) {
	state = result;
	if (timer)
		clearTimeout(timer);
	timer = null;
	const old = child;
	child = null;
	old?.kill();
}

export function codexCancel() {
	finish({ status:"none" });
}

// Resolves once there is a code to show (pending) or an error. save receives the key once the user has signed in
export function codexStart(save: (key: string) => void): Promise<CodexState> {
	finish({ status:"starting" });
	clean();
	return new Promise(resolve => {
		const fail = (error: string) => {
			console.log("codex.ts: login failed: " + error);
			finish({ status:"error", error });
			resolve(state);
		};
		let loginPath = "";
		try {
			loginPath = mkdtempSync(loginParent + loginPrefix);
		} catch (e) {
			return fail((e as Error).message);
		}
		const env: NodeJS.ProcessEnv = { ...process.env, CODEX_HOME:loginPath };
		delete env.OPENAI_API_KEY;
		delete env.CODEX_API_KEY;
		delete env.CODEX_ACCESS_TOKEN;
		const p = spawn(CODEX, ["app-server"], { cwd:loginPath, env, stdio:["pipe", "pipe", "ignore"] });
		child = p;
		// Events of a login already finished or replaced by a new one are ignored
		const current = () => child === p;
		const send = (message) => p.stdin.write(JSON.stringify(message) + "\n");
		timer = setTimeout(() => current() && fail("Codex didn't give a code"), TIMEOUT_CODE);
		p.on("error", (e: NodeJS.ErrnoException) => {
			if (current())
				fail(e.code == "ENOENT" ? "Codex is not installed" : e.message);
			clean();
		});
		p.on("exit", () => {
			rmSync(loginPath, { recursive:true, force:true, maxRetries:3 });
			if (current())
				fail("Codex stopped");
			else
				// Replaced or cancelled while starting
				resolve(state);
		});
		p.stdin.on("error", () => {});
		createInterface({ input:p.stdout }).on("line", line => {
			if (!current())
				return;
			let event;
			try {
				event = JSON.parse(line);
			} catch (e) {
				return;
			}
			if (event?.id !== undefined && event.error)
				return fail(event.error.message ?? "Codex error");
			if (event?.id === 0) {
				send({ method:"initialized", params:{} });
				send({ id:1, method:"account/login/start", params:{ type:"chatgptDeviceCode" } });
			} else if (event?.id === 1) {
				const { verificationUrl, userCode } = event.result ?? {};
				// The link is opened by the browser
				if (typeof verificationUrl !== "string" || !verificationUrl.startsWith("https://") || typeof userCode !== "string")
					return fail("Codex didn't give a code");
				if (timer)
					clearTimeout(timer);
				timer = setTimeout(() => current() && fail("The code has expired"), TIMEOUT);
				state = { status:"pending", url:verificationUrl, code:userCode };
				resolve(state);
			} else if (event?.method === "account/login/completed") {
				if (event.params?.success !== true)
					return fail(event.params?.error ?? "Sign-in refused");
				try {
					save(readFileSync(loginPath + "/auth.json").toString("base64"));
				} catch (e) {
					return fail((e as Error).message);
				}
				finish({ status:"success" });
			}
		});
		send({ id:0, method:"initialize", params:{ clientInfo:{ name:"maxi", title:"mAxI", version:"1" } } });
	});
}

// Without the key "codex", the login copied by codexRun() goes too
export function codexForget() {
	for (const file of ["auth.json", "auth.seed"])
		try {
			if (existsSync(runPath + file))
				rmSync(runPath + file);
		} catch (e) {
			console.error("codex.ts: " + runPath + file, e);
		}
}
