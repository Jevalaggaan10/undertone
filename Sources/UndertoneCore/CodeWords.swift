import Foundation

/// Programming words the speech model tends to hear as something else, with the ways people say them.
///
/// Only words that are not everyday English belong here. Every extra word is one more thing a sentence can be
/// mistaken for, so "closure" and "heap", which are heard correctly anyway, are left out.
public enum CodeWords {
    public static let all: [Term] = list.split(separator: "\n").flatMap { $0.split(separator: ";") }.map { entry in
        let parts = entry.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
        return Term(parts[0], said: parts.count > 1 ? parts[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } : [])
    }
    private static let known = Set(all.map { $0.text.lowercased() })

    /// macOS counts "async", "regex" and "enum" as ordinary words. A correction to one of them is still worth learning.
    public static func contains(_ word: String) -> Bool { known.contains(word.lowercased()) }

    private static let list = """
    iter = itter; init; async = a sync, ay sync; await; enum = e num, ee num; struct; tuple = tupple; regex = reg ex, rej ex; mutex = mew tex
    stdin = standard in, S T D in; stdout = standard out, S T D out; stderr = standard error, S T D err; argv = arg v; argc = arg c; args; kwargs = K W args, quarks
    malloc = mal lock, M alloc; calloc = C alloc; realloc = re alloc; memcpy = mem copy, mem C P Y; memset = mem set; strlen = stir len, string len; printf = print F; println = print line, print L N
    sizeof = size of; typedef = type def; nullptr = null P T R, null ptr; char; const; bool; varchar = var char; substr = sub string, sub stir; concat = con cat; stringify = string if I
    foldl = fold L; foldr = fold R; fold_left = fold left; fold_right = fold right; List.map = list dot map; List.iter = list dot iter; let rec = let wreck; Hashtbl = hash table
    memoize = memo ize, memo eyes; memoization = memo ization; idempotent = I dempotent, item potent; hashmap = hash map; dequeue = de queue, D queue, D Q; enqueue = en queue, N queue; deque = deck
    goroutine = go routine; coroutine = co routine; semaphore; monad; functor; currying; polymorphism; dataclass = data class; lambda; namespace = name space; middleware = middle ware
    parseInt = parse int; forEach = for each; setTimeout = set timeout, set time out; setInterval = set interval; useEffect = use effect; useState = use state; useMemo = use memo; useRef = use ref
    useCallback = use callback, use call back; useContext = use context; useReducer = use reducer; className = class name; innerHTML = inner HTML
    querySelector = query selector; getElementById = get element by ID; addEventListener = add event listener; localStorage = local storage; sessionStorage = session storage; console.log = console dot log
    localhost = local host; webhook = web hook; webhooks = web hooks; endpoint = end point; backend = back end; frontend = front end; codebase = code base; monorepo = mono repo; changelog = change log
    subquery = sub query; upsert = up cert, up sert; schema = skeema; varargs = var args; linter; hotfix = hot fix; semver = sem ver; rebase = re base; dotfiles = dot files; crontab = cron tab; cron = kron
    kubectl = cube control, kube control, cube C T L, cube cuddle, kube cuttle; Kubernetes = cuber netties, kuber netes; k8s = K eights; Docker; Dockerfile = docker file; docker-compose = docker compose; Helm chart = helm chart
    nginx = engine X, engine ex; Postgres = post gress, post gres; PostgreSQL = post gres Q L, post gress Q L; SQLite = sequel lite, sequel light, S Q lite, S Q light; MySQL = my sequel, my S Q L; MongoDB = mongo D B; DynamoDB = dynamo D B
    Redis = red iss, reddis, red ice; Kafka; RabbitMQ = rabbit M Q; Elasticsearch = elastic search; MariaDB = maria D B; Supabase = super base, supa base, soopa base; Firebase = fire base; Firestore = fire store; Prisma = prizma
    Cloudflare = cloud flare; Vercel = ver sell, ver cell, where cell, versel; Netlify = net lify, netlifi; Heroku = her oku; GitHub = git hub; GitLab = git lab; Bitbucket = bit bucket; Terraform = terra form; Ansible; Grafana = gra fana; Datadog = data dog
    npm = N P M; npx = N P X; pnpm = P N P M; yarn; Bun; Deno = dee no; Vite = veet, veat; Vitest = V test, vee test; webpack = web pack; esbuild = E S build; ESLint = E S lint, yes lint; Babel; tsconfig = T S config; package.json = package dot json, package jason
    TypeScript = type script; JavaScript = java script; Node.js = node J S, node dot J S; Next.js = next J S, next dot J S; Vue = view J S; Nuxt = nuxed; Svelte = svelt, sveldt; SvelteKit = svelte kit; Redux = re dux; Zustand = zoo stand, zu stand; Zod
    Tailwind = tail wind; shadcn = shad C N, shad CN; Storybook = story book; Playwright = play wright, play right; Cypress; GraphQL = graph Q L, graph QL; tRPC = T R P C; gRPC = G R P C; protobuf = proto buff, proto buf; WebSocket = web socket; WebSockets = web sockets
    OAuth = oh auth, O auth; JWT = J W T, jot token; CORS = C O R S, cores; CSRF = C S R F, sea surf; YAML = yamel, yam L; JSON = jason, jay son; TOML = tom L; UTF-8 = U T F 8, U T F eight; base64 = base 64, base sixty four; sha256 = sha 256, shah 256; UUID = U U I D
    NumPy = num pie, num pi, numb pie; pandas; Matplotlib = mat plot lib; PyTorch = pie torch, pi torch; TensorFlow = tensor flow; Jupyter = jupiter notebook; pytest = pie test, pi test; Pydantic = pie dantic, pi dantic; FastAPI = fast A P I, fast API; Django = jango
    Flask; SQLAlchemy = sequel alchemy, S Q L alchemy; scikit-learn = psychic learn, sigh kit learn; asyncio = async I O, a sync I O; venv = V env; pip install; pyproject = pie project; __init__ = dunder init; LangChain = lang chain; Ollama = oh llama, O llama
    OCaml = oh camel, O camel, oh caml; Haskell = hask ull, has call; Kotlin = cot lin, cotton lin; Golang = go lang; Elixir; Erlang = er lang; Clojure; Scala = scah la; Tauri = tau ree, towery; Tokio; Serde = sir day, sir dee; Cargo.toml = cargo dot toml, cargo toml
    SwiftUI = swift U I; UIKit = U I kit; Xcode = X code, ex code; CocoaPods = cocoa pods; Gradle = grade L, gray dull; LLVM = L L V M; Clang = C lang; CMake = C make, sea make; Makefile = make file; valgrind = val grind; gdb = G D B; gcc = G C C
    sudo = sue do, sue dough, pseudo; grep = grip, grap; chmod = ch mod, C H mod, change mod; chown = ch own, C H own; mkdir = make dir, M K dir; rsync = R sync, our sync; ssh = S S H; scp = S C P; awk = awk; tmux = T mux, tee mux, team ux; Neovim = neo vim, neo vem; zsh = Z shell, Z S H
    systemd = system D; wget = W get, double U get; ffmpeg = F F M peg; Homebrew = home brew; Vim; Emacs = E macs; VS Code = V S code; Claude Code = clawed code, cloud code; Codex; Copilot = co pilot; MCP = M C P; LLM = L L M; LLMs = L L Ms; RAG pipeline = rag pipeline
    """
}
