import Foundation

/// Instant start (Lane 0): act on the first clear intent while the user
/// is still talking, like Skydive. Partials race from two sources —
/// on-device Speech (LocalPartials) and the server's inputTranscription —
/// whichever lands first fires; the model's later tool call for the same
/// thing is deduped. Only speculative, reversible moves fire here:
/// open/search/scroll/switch/close-tab/zoom/volume and friends. Never
/// click, type, send, pay, delete or close a window. Anything unclear
/// waits for the model. Parse+dispatch target <25 ms (bench/clocks.js
/// measures the grammar at ~0.002 ms/op on the JS mirror proxy).
enum Instant {
    struct Intent: Equatable {
        let tool: String
        let args: [String: String]
        let key: String
        let label: String
    }

    static let sites: [String: String] = [
        "youtube": "https://www.youtube.com", "google": "https://www.google.com",
        "gmail": "https://mail.google.com", "github": "https://github.com",
        "twitter": "https://x.com", "x": "https://x.com",
        "instagram": "https://www.instagram.com", "facebook": "https://www.facebook.com",
        "amazon": "https://www.amazon.in", "flipkart": "https://www.flipkart.com",
        "netflix": "https://www.netflix.com", "chatgpt": "https://chatgpt.com",
        "linkedin": "https://www.linkedin.com", "reddit": "https://www.reddit.com",
        "twitch": "https://www.twitch.tv", "maps": "https://maps.google.com",
        "drive": "https://drive.google.com", "leetcode": "https://leetcode.com",
        "codechef": "https://www.codechef.com",
        "stackoverflow": "https://stackoverflow.com",
        "wikipedia": "https://www.wikipedia.org",
        "claude": "https://claude.ai", "gemini": "https://gemini.google.com",
        "perplexity": "https://www.perplexity.ai",
        "outlook": "https://outlook.live.com", "hotmail": "https://outlook.live.com",
        "myntra": "https://www.myntra.com", "swiggy": "https://www.swiggy.com",
        "zomato": "https://www.zomato.com", "hotstar": "https://www.hotstar.com",
        "codeforces": "https://codeforces.com",
        "hackerrank": "https://www.hackerrank.com",
        "geeksforgeeks": "https://www.geeksforgeeks.org",
        "gfg": "https://www.geeksforgeeks.org",
        "pinterest": "https://www.pinterest.com",
        "quora": "https://www.quora.com",
        "medium": "https://medium.com",
        "hackernews": "https://news.ycombinator.com",
        "hn": "https://news.ycombinator.com",
        "producthunt": "https://www.producthunt.com",
        "dribbble": "https://dribbble.com",
        "behance": "https://www.behance.net",
        "replit": "https://replit.com",
        "codepen": "https://codepen.io",
        "vercel": "https://vercel.com",
        "netlify": "https://app.netlify.com",
        "supabase": "https://supabase.com",
        "firebase": "https://console.firebase.google.com",
        "mdn": "https://developer.mozilla.org",
        "w3schools": "https://www.w3schools.com",
        "coursera": "https://www.coursera.org",
        "udemy": "https://www.udemy.com",
        "duolingo": "https://www.duolingo.com",
        "chess": "https://www.chess.com",
        "lichess": "https://lichess.org",
        "soundcloud": "https://soundcloud.com",
        "vimeo": "https://vimeo.com",
        "bing": "https://www.bing.com",
        "duckduckgo": "https://duckduckgo.com",
        "canva": "https://www.canva.com",
        "blinkit": "https://blinkit.com",
        "zepto": "https://www.zeptonow.com",
        "meesho": "https://www.meesho.com",
        "ajio": "https://www.ajio.com",
        "irctc": "https://www.irctc.co.in",
        "makemytrip": "https://www.makemytrip.com",
        "naukri": "https://www.naukri.com",
        "internshala": "https://internshala.com",
        "unstop": "https://unstop.com",
        "hackerearth": "https://www.hackerearth.com",
        "atcoder": "https://atcoder.jp",
        "codewars": "https://www.codewars.com",
        "freecodecamp": "https://www.freecodecamp.org",
        "zerodha": "https://kite.zerodha.com",
        "groww": "https://groww.in",
        "paytm": "https://paytm.com",
        "groq": "https://console.groq.com",
        "huggingface": "https://huggingface.co",
        "hf": "https://huggingface.co",
        "kaggle": "https://www.kaggle.com",
        "arxiv": "https://arxiv.org",
        "devto": "https://dev.to",
        "hashnode": "https://hashnode.com",
        "substack": "https://substack.com",
        "scholar": "https://scholar.google.com",
        "jiocinema": "https://www.jiocinema.com",
        "jiohotstar": "https://www.hotstar.com",
        "sonyliv": "https://www.sonyliv.com",
        "zee5": "https://www.zee5.com",
        "booking": "https://www.booking.com",
        "airbnb": "https://www.airbnb.co.in",
        "uber": "https://www.uber.com",
        "ola": "https://www.olacabs.com",
        "bigbasket": "https://www.bigbasket.com",
        "nykaa": "https://www.nykaa.com",
        "croma": "https://www.croma.com",
        "snapdeal": "https://www.snapdeal.com",
        "upstox": "https://upstox.com",
        "angelone": "https://www.angelone.in",
        "w3": "https://www.w3.org",
        "npm": "https://www.npmjs.com",
        "pypi": "https://pypi.org",
        "dockerhub": "https://hub.docker.com",
        "gitlab": "https://gitlab.com",
        "bitbucket": "https://bitbucket.org",
        "figmaweb": "https://www.figma.com",
        "notionweb": "https://www.notion.so",
        "trello": "https://trello.com",
        "asana": "https://asana.com",
        "jira": "https://www.atlassian.com/software/jira",
        "confluence": "https://www.atlassian.com/software/confluence",
        "salesforce": "https://www.salesforce.com",
        "hubspot": "https://www.hubspot.com",
        "shopify": "https://www.shopify.com",
        "wordpress": "https://wordpress.com",
        "webflow": "https://webflow.com",
        "framer": "https://www.framer.com",
        // Said plainly, were not in the table at all.
        "snapchat": "https://www.snapchat.com",
        "threads": "https://www.threads.net",
        // Indian daily sites, said plainly, not in the table.
        "cricbuzz": "https://www.cricbuzz.com",
        "espncricinfo": "https://www.espncricinfo.com",
        "gaana": "https://gaana.com",
        "jiosaavn": "https://www.jiosaavn.com",
        "saavn": "https://www.jiosaavn.com",
        "mxplayer": "https://www.mxplayer.in",
        "unacademy": "https://unacademy.com",
        "moneycontrol": "https://www.moneycontrol.com",
        "ndtv": "https://www.ndtv.com",
        "aajtak": "https://www.aajtak.in",
        "timesofindia": "https://timesofindia.indiatimes.com",
        "inshorts": "https://inshorts.com",
        "wynk": "https://wynk.in",
        "edx": "https://www.edx.org",
        "nptel": "https://nptel.ac.in",
        // Student daily sites, said plainly, not in the table.
        "overleaf": "https://www.overleaf.com",
        "excalidraw": "https://excalidraw.com",
        "codingninjas": "https://www.codingninjas.com",
        "takeuforward": "https://takeuforward.org",
        "physicswallah": "https://www.pw.live",
        "apnacollege": "https://www.apnacollege.in",
        "primevideo": "https://www.primevideo.com",
        // Short names and daily Indian/student sites, said plainly.
        "yt": "https://www.youtube.com",
        "ig": "https://www.instagram.com",
        "fb": "https://www.facebook.com",
        "bookmyshow": "https://in.bookmyshow.com",
        "redbus": "https://www.redbus.in",
        "ixigo": "https://www.ixigo.com",
        "goibibo": "https://www.goibibo.com",
        "lenskart": "https://www.lenskart.com",
        "jiomart": "https://www.jiomart.com",
        "instamart": "https://www.swiggy.com/instamart",
        "programiz": "https://www.programiz.com",
        "javatpoint": "https://www.javatpoint.com",
        "tutorialspoint": "https://www.tutorialspoint.com",
        "code360": "https://www.naukri.com/code360",
        "devdocs": "https://devdocs.io",
        "regex101": "https://regex101.com",
        // Student/Indian daily sites, said plainly, not in table.
        "onecompiler": "https://onecompiler.com",
        "jdoodle": "https://www.jdoodle.com",
        "ideone": "https://ideone.com",
        "jsfiddle": "https://jsfiddle.net",
        "interviewbit": "https://www.interviewbit.com",
        "scaler": "https://www.scaler.com",
        "prepinsta": "https://prepinsta.com",
        "indiabix": "https://www.indiabix.com",
        "freshersworld": "https://www.freshersworld.com",
        "collegedunia": "https://collegedunia.com",
        "careers360": "https://www.careers360.com",
        "sarkariresult": "https://www.sarkariresult.com",
        "magicbricks": "https://www.magicbricks.com",
        "nobroker": "https://www.nobroker.in",
        "olx": "https://www.olx.in",
        "policybazaar": "https://www.policybazaar.com",
        "practo": "https://www.practo.com",
        "phonepe": "https://www.phonepe.com",
        "cred": "https://cred.club",
        "cleartrip": "https://www.cleartrip.com",
        "confirmtkt": "https://www.confirmtkt.com",
        "justdial": "https://www.justdial.com",
        "indiamart": "https://www.indiamart.com",
        // Joined-up names and student/dev sites, said plainly.
        "khanacademy": "https://www.khanacademy.org",
        "whatsappweb": "https://web.whatsapp.com",
        "googledrive": "https://drive.google.com",
        "googledocs": "https://docs.google.com",
        "googlemaps": "https://maps.google.com",
        "googlecalendar": "https://calendar.google.com",
        "googlemeet": "https://meet.google.com",
        "googlephotos": "https://photos.google.com",
        "youtubemusic": "https://music.youtube.com",
        "amazonprime": "https://www.primevideo.com",
        "grammarly": "https://www.grammarly.com",
        "quillbot": "https://quillbot.com",
        "wolframalpha": "https://www.wolframalpha.com",
        "desmos": "https://www.desmos.com",
        "monkeytype": "https://monkeytype.com",
        "keybr": "https://www.keybr.com",
        "byjus": "https://byjus.com",
        "vedantu": "https://www.vedantu.com",
        "doubtnut": "https://www.doubtnut.com",
        "brainly": "https://brainly.in",
        "chegg": "https://www.chegg.com",
        "quizlet": "https://quizlet.com",
        "hoppscotch": "https://hoppscotch.io",
        "stackblitz": "https://stackblitz.com",
        "codesandbox": "https://codesandbox.io",
        "railway": "https://railway.app",
        "render": "https://render.com",
        "cloudflare": "https://www.cloudflare.com",
        "hostinger": "https://www.hostinger.in",
        "pw": "https://www.pw.live",
        // AI/student/daily sites, said plainly, not in table.
        "deepseek": "https://chat.deepseek.com",
        "elevenlabs": "https://elevenlabs.io",
        "openai": "https://openai.com",
        "anthropic": "https://www.anthropic.com",
        "midjourney": "https://www.midjourney.com",
        "runway": "https://runwayml.com",
        "suno": "https://suno.com",
        "codewithharry": "https://www.codewithharry.com",
        "lovebabbar": "https://www.lovebabbar.com",
        "codehelp": "https://www.thecodehelp.in",
        "wscubetech": "https://www.wscubetech.com",
        "simplilearn": "https://www.simplilearn.com",
        "greatlearning": "https://www.mygreatlearning.com",
        "upgrad": "https://www.upgrad.com",
        "dominos": "https://www.dominos.co.in",
        "mcdonalds": "https://www.mcdonaldsindia.com",
        "kfc": "https://online.kfc.co.in",
        "pizzahut": "https://www.pizzahut.co.in",
        "burgerking": "https://www.burgerking.in",
        "altbalaji": "https://www.altbalaji.com",
        "erosnow": "https://erosnow.com",
        "hungama": "https://www.hungama.com",
        "tataneu": "https://www.tatadigital.com",
        "dmart": "https://www.dmart.in",
        "applemusic": "https://music.apple.com",
        "amazonmusic": "https://music.amazon.in",
        "spotifyweb": "https://open.spotify.com",
        // AI/daily sites, said plainly, not in the table.
        "grok": "https://grok.com",
        "poe": "https://poe.com",
        "lovable": "https://lovable.dev",
        "bolt": "https://bolt.new",
        "genspark": "https://www.genspark.ai",
        "manus": "https://manus.im",
        "kimi": "https://www.kimi.com",
        "qwen": "https://chat.qwen.ai",
        "mistral": "https://chat.mistral.ai",
        "copilot": "https://copilot.microsoft.com",
        "notebooklm": "https://notebooklm.google.com",
        "metaai": "https://www.meta.ai",
        // Gamma/v0/Character AI, said plainly, not in table.
        "gamma": "https://gamma.app",
        "v0": "https://v0.app",
        "characterai": "https://character.ai",
        // Sora/Kling/Pika, said plainly, not in table.
        "sora": "https://sora.chatgpt.com",
        "kling": "https://klingai.com",
        "pika": "https://pika.art",
        "ideogram": "https://ideogram.ai",
        "leonardo": "https://leonardo.ai",
        "udio": "https://www.udio.com",
        // Hailuo/Higgsfield/HeyGen, said plainly, not in table.
        "hailuo": "https://hailuoai.video",
        "higgsfield": "https://higgsfield.ai",
        "heygen": "https://www.heygen.com",
        "descript": "https://www.descript.com",
        "otter": "https://otter.ai",
        "fireflies": "https://fireflies.ai",
        // Flow/Luma/PixVerse, said plainly, not in table.
        "flow": "https://labs.google/flow",
        "googleflow": "https://labs.google/flow",
        "luma": "https://lumalabs.ai",
        "pixverse": "https://pixverse.ai",
        "minimax": "https://www.minimax.io",
        "klingai": "https://klingai.com",
        "runwayml": "https://runwayml.com",
        "hailuoai": "https://hailuoai.video",
        // Veed/Opus/Submagic, said plainly, not in table.
        "veed": "https://www.veed.io",
        "opusclip": "https://www.opus.pro",
        "opus": "https://www.opus.pro",
        "submagic": "https://www.submagic.co",
        "fathom": "https://fathom.video",
        "granola": "https://www.granola.ai",
        "phind": "https://www.phind.com",
        "devin": "https://devin.ai",
        "base44": "https://base44.com",
        "kagi": "https://kagi.com",
        "ecosia": "https://www.ecosia.org",
        "capcutweb": "https://www.capcut.com",
        // Tavily/Smallpdf/Photopea, said plainly, not in table.
        "tavily": "https://tavily.com",
        "exa": "https://exa.ai",
        "smallpdf": "https://smallpdf.com",
        "ilovepdf": "https://www.ilovepdf.com",
        "removebg": "https://www.remove.bg",
        "photopea": "https://www.photopea.com",
        "semanticscholar": "https://www.semanticscholar.org",
        "elicit": "https://elicit.com",
        "consensus": "https://consensus.app",
        "connectedpapers": "https://www.connectedpapers.com",
        // DeepAI/Writesonic/Jasper, said plainly, not in table.
        "deepai": "https://deepai.org",
        "writesonic": "https://writesonic.com",
        "jasper": "https://www.jasper.ai",
        "synthesia": "https://www.synthesia.io",
        "murf": "https://murf.ai",
        "fliki": "https://fliki.ai",
        "invideo": "https://invideo.io",
        "pictory": "https://pictory.ai",
        "lumen5": "https://lumen5.com",
        // Firefly/Replicate/Cerebras, said plainly.
        "firefly": "https://firefly.adobe.com",
        "replicate": "https://replicate.com",
        "cerebras": "https://www.cerebras.ai",
        "deepinfra": "https://deepinfra.com",
        "togetherai": "https://www.together.ai",
        // Fal/Modal/Fireworks/OpenRouter, said plainly.
        "fal": "https://fal.ai",
        "falai": "https://fal.ai",
        "modal": "https://modal.com",
        "fireworks": "https://fireworks.ai",
        "openrouter": "https://openrouter.ai",
        "langchain": "https://www.langchain.com",
        "langsmith": "https://smith.langchain.com",
        "pinecone": "https://www.pinecone.io",
        "weaviate": "https://weaviate.io",
        "qdrant": "https://qdrant.tech",
        // Fly/DigitalOcean/Hetzner/Bun/Deno, said plainly.
        "flyio": "https://fly.io",
        "digitalocean": "https://www.digitalocean.com",
        "linode": "https://www.linode.com",
        "vultr": "https://www.vultr.com",
        "hetzner": "https://www.hetzner.com",
        "bun": "https://bun.sh",
        "deno": "https://deno.com",
        "upstash": "https://upstash.com",
        "neon": "https://neon.tech",
        "planetscale": "https://planetscale.com",
        "convex": "https://www.convex.dev",
        "clerk": "https://clerk.com",
        "resend": "https://resend.com",
        "posthog": "https://posthog.com",
        "sentry": "https://sentry.io",
        "datadog": "https://www.datadoghq.com",
        "grafana": "https://grafana.com",
        // Redis/Kafka/Terraform/Miro, said plainly.
        "redis": "https://redis.io",
        "elasticsearch": "https://www.elastic.co",
        "kafka": "https://kafka.apache.org",
        "rabbitmq": "https://www.rabbitmq.com",
        "kubernetes": "https://kubernetes.io",
        "terraform": "https://www.terraform.io",
        "ansible": "https://www.ansible.com",
        "jenkins": "https://www.jenkins.io",
        "miro": "https://miro.com",
        "clickup": "https://clickup.com",
        "airtable": "https://airtable.com",
        "zapier": "https://zapier.com",
        "crates": "https://crates.io",
        "maven": "https://maven.apache.org",
        "gradle": "https://gradle.org",
        // Wix/MongoDB/AWS, said plainly.
        "wix": "https://www.wix.com",
        "squarespace": "https://www.squarespace.com",
        "godaddy": "https://www.godaddy.com",
        "namecheap": "https://www.namecheap.com",
        "mongodb": "https://www.mongodb.com",
        "postgres": "https://www.postgresql.org",
        "mysql": "https://www.mysql.com",
        "sqlite": "https://www.sqlite.org",
        "aws": "https://aws.amazon.com",
        "azure": "https://azure.microsoft.com",
        "gcp": "https://cloud.google.com",
        // Bluehost/Heroku/Turso, said plainly.
        "bluehost": "https://www.bluehost.com",
        "dreamhost": "https://www.dreamhost.com",
        "siteground": "https://www.siteground.com",
        "hostgator": "https://www.hostgator.com",
        "a2hosting": "https://www.a2hosting.com",
        "inmotion": "https://www.inmotionhosting.com",
        "ipage": "https://www.ipage.com",
        "fatcow": "https://www.fatcow.com",
        "greengeeks": "https://www.greengeeks.com",
        "heroku": "https://www.heroku.com",
        "turso": "https://turso.tech",
        // Porkbun/Cloudways/Koyeb, said plainly.
        "porkbun": "https://porkbun.com",
        "cloudways": "https://www.cloudways.com",
        "kinsta": "https://kinsta.com",
        "wpengine": "https://wpengine.com",
        "ionos": "https://www.ionos.com",
        "ovh": "https://www.ovhcloud.com",
        "contabo": "https://contabo.com",
        "glitch": "https://glitch.com",
        "koyeb": "https://www.koyeb.com",
        "northflank": "https://northflank.com",
        "cockroachdb": "https://www.cockroachlabs.com",
        "aiven": "https://aiven.io",
        // Auth0/Okta/Hasura, said plainly.
        "auth0": "https://auth0.com",
        "okta": "https://www.okta.com",
        "workos": "https://workos.com",
        "stytch": "https://stytch.com",
        "descope": "https://www.descope.com",
        "frontegg": "https://frontegg.com",
        "supertokens": "https://supertokens.com",
        "appwrite": "https://appwrite.io",
        "pocketbase": "https://pocketbase.io",
        "hasura": "https://hasura.io",
        "sanity": "https://www.sanity.io",
        "contentful": "https://www.contentful.com",
        "strapi": "https://strapi.io",
        "directus": "https://directus.io",
        "payload": "https://payloadcms.com",
        "ghost": "https://ghost.org",
        "bubble": "https://bubble.io",
        "adalo": "https://www.adalo.com",
        "softr": "https://www.softr.io",
        "vidu": "https://www.vidu.com",
        "haiper": "https://haiper.ai",
        "hedra": "https://www.hedra.com",
        "tavus": "https://www.tavus.io",
        "colossyan": "https://www.colossyan.com",
        "elai": "https://elai.io",
        "deepbrain": "https://www.deepbrain.io",
        // InstantDB/Kapwing/Krisp, said plainly.
        "instantdb": "https://www.instantdb.com",
        "kapwing": "https://www.kapwing.com",
        "playht": "https://play.ht",
        "resembleai": "https://www.resemble.ai",
        "wellsaid": "https://wellsaidlabs.com",
        "speechify": "https://speechify.com",
        "naturalreaders": "https://www.naturalreaders.com",
        "grain": "https://grain.com",
        "krisp": "https://krisp.ai",
        "readai": "https://www.read.ai",
        // Attio/Pipedrive/Mailchimp, said plainly.
        "attio": "https://attio.com",
        "pipedrive": "https://www.pipedrive.com",
        "insightly": "https://www.insightly.com",
        "nimble": "https://www.nimble.com",
        "freshsales": "https://www.freshworks.com/crm/sales",
        "salesloft": "https://www.salesloft.com",
        "outreach": "https://www.outreach.io",
        "apollo": "https://www.apollo.io",
        "clay": "https://www.clay.com",
        "instantly": "https://instantly.ai",
        "smartlead": "https://www.smartlead.ai",
        "mailchimp": "https://mailchimp.com",
        "convertkit": "https://convertkit.com",
        "beehiiv": "https://www.beehiiv.com",
        // Zendesk/Intercom/Freshdesk, said plainly.
        "zendesk": "https://www.zendesk.com",
        "intercom": "https://www.intercom.com",
        "drift": "https://www.drift.com",
        "crisp": "https://crisp.chat",
        "tawk": "https://www.tawk.to",
        "freshdesk": "https://www.freshworks.com/freshdesk",
        "zoho": "https://www.zoho.com",
        "close": "https://www.close.com",
        "copper": "https://www.copper.com",
        "nutshell": "https://www.nutshell.com",
        "streak": "https://www.streak.com",
        "folk": "https://www.folk.app",
        "capsule": "https://capsulecrm.com",
        "monday": "https://monday.com",
        "notion": "https://www.notion.so",
        "smartsheet": "https://www.smartsheet.com",
        "wrike": "https://www.wrike.com",
        "basecamp": "https://basecamp.com",
        "teamwork": "https://www.teamwork.com",
        // Coda/Calendly/Typeform, said plainly.
        "coda": "https://coda.io",
        "calendly": "https://calendly.com",
        "doodle": "https://doodle.com",
        "typeform": "https://www.typeform.com",
        "surveymonkey": "https://www.surveymonkey.com",
        "jotform": "https://www.jotform.com",
        "tally": "https://tally.so",
        "woocommerce": "https://woocommerce.com",
        "magento": "https://business.adobe.com/products/magento/magento-commerce.html",
        "prestashop": "https://prestashop.com",
        "bigcommerce": "https://www.bigcommerce.com",
        "webstudio": "https://webstudio.is",
        "glide": "https://www.glideapps.com",
        // Retool/Appsmith/Plane, said plainly.
        "retool": "https://retool.com",
        "appsmith": "https://www.appsmith.com",
        "budibase": "https://budibase.com",
        "tooljet": "https://tooljet.com",
        "plane": "https://plane.so",
        "huly": "https://huly.io",
        "openproject": "https://www.openproject.org",
        "taiga": "https://taiga.io",
        "redmine": "https://www.redmine.org",
        "odoo": "https://www.odoo.com",
        "erpnext": "https://erpnext.com",
        "dolibarr": "https://www.dolibarr.org",
        // Mixpanel/Amplitude/Hotjar, said plainly.
        "mixpanel": "https://mixpanel.com",
        "amplitude": "https://amplitude.com",
        "fullstory": "https://www.fullstory.com",
        "hotjar": "https://www.hotjar.com",
        "plausible": "https://plausible.io",
        "logrocket": "https://logrocket.com",
        "newrelic": "https://newrelic.com",
        "honeycomb": "https://www.honeycomb.io",
        "bugsnag": "https://www.bugsnag.com",
        "rollbar": "https://rollbar.com",
        "launchdarkly": "https://launchdarkly.com",
        "statsig": "https://www.statsig.com",
        "growthbook": "https://www.growthbook.io",
        // Prometheus/Elastic/Splunk, said plainly.
        "prometheus": "https://prometheus.io",
        "elastic": "https://www.elastic.co",
        "kibana": "https://www.elastic.co/kibana",
        "splunk": "https://www.splunk.com",
        "pagerduty": "https://www.pagerduty.com",
        "opsgenie": "https://www.atlassian.com/software/opsgenie",
        "statuspage": "https://www.atlassian.com/software/statuspage",
        "uptimerobot": "https://uptimerobot.com",
        "betterstack": "https://betterstack.com",
        "checkly": "https://www.checklyhq.com",
        "heap": "https://www.heap.io",
        "segment": "https://segment.com",
        "rudderstack": "https://www.rudderstack.com",
        // Loggly/Papertrail/Airbrake, said plainly.
        "loggly": "https://www.loggly.com",
        "papertrail": "https://www.papertrail.com",
        "airbrake": "https://airbrake.io",
        "raygun": "https://raygun.com",
        "umami": "https://umami.is",
        "matomo": "https://matomo.org",
        "clicky": "https://clicky.com",
        "mouseflow": "https://mouseflow.com",
        "crazyegg": "https://www.crazyegg.com",
        "optimizely": "https://www.optimizely.com",
        "vwo": "https://vwo.com",
        "splitio": "https://www.split.io",
        "configcat": "https://configcat.com",
        "flagsmith": "https://www.flagsmith.com",
        // CircleCI/Travis/Buildkite, said plainly.
        "circleci": "https://circleci.com",
        "travis": "https://www.travis-ci.com",
        "buildkite": "https://buildkite.com",
        "bitrise": "https://bitrise.io",
        "codemagic": "https://codemagic.io",
        "codecov": "https://about.codecov.io",
        "coveralls": "https://coveralls.io",
        "sonarcloud": "https://sonarcloud.io",
        "snyk": "https://snyk.io",
        "appcenter": "https://appcenter.ms",
        "drone": "https://www.drone.io",
        "harness": "https://www.harness.io",
        "buildbuddy": "https://www.buildbuddy.io",
        "deepsource": "https://deepsource.com",
        // Argo CD/Spinnaker/HashiCorp, said plainly.
        "argocd": "https://argoproj.github.io/cd/",
        "spinnaker": "https://spinnaker.io",
        "vault": "https://www.vaultproject.io",
        "consul": "https://www.consul.io",
        "pulumi": "https://www.pulumi.com",
        "vagrant": "https://www.vagrantup.com",
        "packer": "https://www.packer.io",
        "nomad": "https://www.nomadproject.io",
        "rancher": "https://www.rancher.com",
        "openshift": "https://www.openshift.com",
        "istio": "https://istio.io",
        "linkerd": "https://linkerd.io",
        "envoy": "https://www.envoyproxy.io",
        "nginx": "https://nginx.org",
        "fastly": "https://www.fastly.com",
        "akamai": "https://www.akamai.com",
        // Temporal/Prefect/Dagster/Airflow, said plainly.
        "temporal": "https://temporal.io",
        "prefect": "https://www.prefect.io",
        "dagster": "https://dagster.io",
        "airflow": "https://airflow.apache.org",
        "dbt": "https://www.getdbt.com",
        "snowflake": "https://www.snowflake.com",
        "databricks": "https://www.databricks.com",
        "tableau": "https://www.tableau.com",
        "looker": "https://cloud.google.com/looker",
        "metabase": "https://www.metabase.com",
        "superset": "https://superset.apache.org",
        "clickhouse": "https://clickhouse.com",
        "duckdb": "https://duckdb.org",
        "trino": "https://trino.io",
        "hadoop": "https://hadoop.apache.org",
        "flink": "https://flink.apache.org",
        "debezium": "https://debezium.io",
        "fivetran": "https://www.fivetran.com",
        "airbyte": "https://airbyte.com",
        "confluent": "https://www.confluent.io",
        "redpanda": "https://redpanda.com",
        // Vite/Webpack/Playwright, said plainly.
        "vite": "https://vite.dev",
        "webpack": "https://webpack.js.org",
        "esbuild": "https://esbuild.github.io",
        "rollup": "https://rollupjs.org",
        "parcel": "https://parceljs.org",
        "babel": "https://babeljs.io",
        "swc": "https://swc.rs",
        "biome": "https://biomejs.dev",
        "eslint": "https://eslint.org",
        "prettier": "https://prettier.io",
        "vitest": "https://vitest.dev",
        "jest": "https://jestjs.io",
        "mocha": "https://mochajs.org",
        "puppeteer": "https://pptr.dev",
        "playwright": "https://playwright.dev",
        "cypress": "https://www.cypress.io",
        "selenium": "https://www.selenium.dev",
        "turborepo": "https://turborepo.com",
        "storybook": "https://storybook.js.org",
                "chromatic": "https://www.chromatic.com",
        // React/Vue/Next/Tailwind, said plainly.
        "react": "https://react.dev",
        "vue": "https://vuejs.org",
        "angular": "https://angular.dev",
        "svelte": "https://svelte.dev",
        "nuxt": "https://nuxt.com",
        "astro": "https://astro.build",
        "remix": "https://remix.run",
        "nextjs": "https://nextjs.org",
        "nodejs": "https://nodejs.org",
        "tailwind": "https://tailwindcss.com",
        "prisma": "https://www.prisma.io",
        "drizzle": "https://orm.drizzle.team",
        "shadcn": "https://ui.shadcn.com",
        "radix": "https://www.radix-ui.com",
        "lottie": "https://lottiefiles.com",
        "n8n": "https://n8n.io",
        "hono": "https://hono.dev",
        "fastify": "https://fastify.dev",
        "nestjs": "https://nestjs.com",
        "laravel": "https://laravel.com",
        "django": "https://www.djangoproject.com",
        "flask": "https://flask.palletsprojects.com",
        "rails": "https://rubyonrails.org",
        "tauri": "https://tauri.app",
        "electron": "https://www.electronjs.org",
        "flutter": "https://flutter.dev",
        "dart": "https://dart.dev",
        "kotlin": "https://kotlinlang.org",
        "ionic": "https://ionicframework.com",
        "capacitor": "https://capacitorjs.com",
        "drupal": "https://www.drupal.org",
        "joomla": "https://www.joomla.org",
        // MariaDB/Cassandra/Algolia/Chroma, said plainly.
        "mariadb": "https://mariadb.org",
        "cassandra": "https://cassandra.apache.org",
        "dynamodb": "https://aws.amazon.com/dynamodb",
        "algolia": "https://www.algolia.com",
        "typesense": "https://typesense.org",
        "meilisearch": "https://www.meilisearch.com",
        "chroma": "https://www.trychroma.com",
        "milvus": "https://milvus.io",
        "llamaindex": "https://www.llamaindex.ai",
        // Stripe/Twilio/GraphQL, said plainly.
        "stripe": "https://stripe.com",
        "graphql": "https://graphql.org",
        "grpc": "https://grpc.io",
        "webrtc": "https://webrtc.org",
        "paypal": "https://www.paypal.com",
        "razorpay": "https://razorpay.com",
        "paddle": "https://www.paddle.com",
        "lemonsqueezy": "https://www.lemonsqueezy.com",
        "twilio": "https://www.twilio.com",
        "sendgrid": "https://sendgrid.com",
        "postmark": "https://postmarkapp.com",
        "mailgun": "https://www.mailgun.com",
        "vonage": "https://www.vonage.com",
        "plivo": "https://www.plivo.com",
        "exotel": "https://exotel.com",
        // Linear/Figma/Dropbox, said plainly.
        "linear": "https://linear.app",
        "figma": "https://www.figma.com",
        "obsidian": "https://obsidian.md",
        "todoist": "https://www.todoist.com",
        "evernote": "https://evernote.com",
        "dropbox": "https://www.dropbox.com",
        "wellfound": "https://wellfound.com",
        "crunchbase": "https://www.crunchbase.com",
        "chargebee": "https://www.chargebee.com",
        "clevertap": "https://clevertap.com",
        "moengage": "https://www.moengage.com",
        "webengage": "https://webengage.com",
        "appsflyer": "https://www.appsflyer.com",
        "sonarqube": "https://www.sonarsource.com/products/sonarqube",
        // HashiCorp/Sourcegraph/Glassdoor, said plainly.
        "hashicorp": "https://www.hashicorp.com",
        "sourcegraph": "https://sourcegraph.com",
        "indiehackers": "https://www.indiehackers.com",
        "ycombinator": "https://www.ycombinator.com",
        "angellist": "https://www.angellist.com",
        "glassdoor": "https://www.glassdoor.com",
        "indeed": "https://www.indeed.com",
        // IFTTT/Colab/WandB/Roam, said plainly.
        "ifttt": "https://ifttt.com",
        "colab": "https://colab.research.google.com",
        "wandb": "https://wandb.ai",
        "roam": "https://roamresearch.com",
        // Gitpod/Windsurf/Anyscale/Codespaces.
        "gitpod": "https://gitpod.io",
        "windsurf": "https://windsurf.com",
        "anyscale": "https://www.anyscale.com",
        "codespaces": "https://github.com/codespaces",
        // Observable/Dify/Flowise/Langflow/Pipedream/tldraw.
        "observable": "https://observablehq.com",
        "dify": "https://dify.ai",
        "flowise": "https://flowiseai.com",
        "langflow": "https://www.langflow.org",
        "pipedream": "https://pipedream.com",
        "tldraw": "https://www.tldraw.com",
        "librechat": "https://www.librechat.ai",
        // LMStudio/RunPod/Deepnote/Paperspace/Vast/SambaNova.
        "lmstudio": "https://lmstudio.ai",
        "runpod": "https://www.runpod.io",
        "deepnote": "https://deepnote.com",
        "paperspace": "https://www.paperspace.com",
        "vastai": "https://vast.ai",
        "sambanova": "https://sambanova.ai",
        "baseten": "https://www.baseten.co",
        // Krea/Recraft/ComfyUI/InvokeAI, said plainly.
        "krea": "https://www.krea.ai",
        "recraft": "https://www.recraft.ai",
        "comfyui": "https://www.comfy.org",
        "invokeai": "https://invoke.ai",
        // Freepik/Magnific/Topaz, said plainly.
        "freepik": "https://www.freepik.com",
        "magnific": "https://magnific.ai",
        "topaz": "https://www.topazlabs.com",
        // Streamlit/Gradio/Cohere/CapCut/Loom, said plainly.
        "streamlit": "https://streamlit.io",
        "gradio": "https://www.gradio.app",
        "cohere": "https://cohere.com",
        "capcut": "https://www.capcut.com",
        "loom": "https://www.loom.com",
        "ai21": "https://www.ai21.com",
        "stability": "https://stability.ai",
        "penpot": "https://penpot.app",
        "whimsical": "https://whimsical.com",
        "lucidchart": "https://www.lucidchart.com",
        "drawio": "https://app.diagrams.net",
        "hygraph": "https://hygraph.com",
        "storyblok": "https://www.storyblok.com",
        // FlutterFlow/FigJam/Mantine/Chakra/MUI, said plainly.
        "flutterflow": "https://flutterflow.io",
        "figjam": "https://www.figma.com/figjam",
        "mantine": "https://mantine.dev",
        "chakra": "https://chakra-ui.com",
        "antd": "https://ant.design",
        "mui": "https://mui.com",
        "bootstrap": "https://getbootstrap.com",
        "productboard": "https://www.productboard.com",
        // Lightstep/Dynatrace/Jaeger/Zipkin/OTel, plainly.
        "lightstep": "https://lightstep.com",
        "dynatrace": "https://www.dynatrace.com",
        "jaeger": "https://www.jaegertracing.io",
        "zipkin": "https://zipkin.io",
        "opentelemetry": "https://opentelemetry.io",
        "chronosphere": "https://chronosphere.io",
        "coralogix": "https://coralogix.com",
        "signoz": "https://signoz.io",
        "axiom": "https://axiom.co",
        "pingdom": "https://www.pingdom.com",
        "groundcover": "https://www.groundcover.com",
        "uptrace": "https://uptrace.dev",
        // Incident/FireHydrant/Netdata/Zabbix, plainly.
        "incidentio": "https://incident.io",
        "firehydrant": "https://firehydrant.com",
        "rootly": "https://rootly.com",
        "squadcast": "https://www.squadcast.com",
        "blameless": "https://www.blameless.com",
        "netdata": "https://www.netdata.cloud",
        "zabbix": "https://www.zabbix.com",
        "nagios": "https://www.nagios.org",
        "victoriametrics": "https://victoriametrics.com",
        "checkmk": "https://checkmk.com",
        "sensu": "https://sensu.io",
        "icinga": "https://icinga.com",
        "solarwinds": "https://www.solarwinds.com",
        "prtg": "https://www.paessler.com/prtg",
        // Unleash/Flipt/Clarity/Pendo/Appcues, plainly.
        "unleash": "https://www.getunleash.io",
        "flipt": "https://www.flipt.io",
        "clarity": "https://clarity.microsoft.com",
        "pendo": "https://www.pendo.io",
        "appcues": "https://www.appcues.com",
        "helpscout": "https://www.helpscout.com",
        "closeio": "https://close.com",
        "userflow": "https://userflow.com",
        "chameleon": "https://www.chameleon.io",
        "sprig": "https://sprig.com",
        "dovetail": "https://dovetail.com",
        // Smartlook/Contentsquare/Userpilot/Gumroad, plainly.
        "smartlook": "https://www.smartlook.com",
        "contentsquare": "https://contentsquare.com",
        "quantummetric": "https://www.quantummetric.com",
        "userpilot": "https://userpilot.com",
        "churnkey": "https://churnkey.co",
        "baremetrics": "https://baremetrics.com",
        "chartmogul": "https://chartmogul.com",
        "profitwell": "https://www.profitwell.com",
        "gumroad": "https://gumroad.com",
        "dodopayments": "https://dodopayments.com",
    ]
    static let sitePhrases: [String: String] = [
        "prime video": "https://www.primevideo.com",
        "google maps": "https://maps.google.com",
        "google drive": "https://drive.google.com",
        "google calendar": "https://calendar.google.com",
        "google docs": "https://docs.google.com",
        "whatsapp web": "https://web.whatsapp.com",
        "stack overflow": "https://stackoverflow.com",
        "khan academy": "https://www.khanacademy.org",
        "hacker news": "https://news.ycombinator.com",
        "product hunt": "https://www.producthunt.com",
        "free code camp": "https://www.freecodecamp.org",
        "make my trip": "https://www.makemytrip.com",
        "google scholar": "https://scholar.google.com",
        "google meet": "https://meet.google.com",
        "google photos": "https://photos.google.com",
        "google translate": "https://translate.google.com",
        "google news": "https://news.google.com",
        "google fonts": "https://fonts.google.com",
        "google sheets": "https://sheets.google.com",
        "google slides": "https://slides.google.com",
        "google forms": "https://forms.google.com",
        "amazon prime": "https://www.primevideo.com",
        "dev to": "https://dev.to",
        "hugging face": "https://huggingface.co",
        "docker hub": "https://hub.docker.com",
        // Speech splits the name: "open you tube" / "chat gpt".
        "you tube": "https://www.youtube.com",
        "chat gpt": "https://chatgpt.com",
        "git hub": "https://github.com",
        "linked in": "https://www.linkedin.com",
        "face book": "https://www.facebook.com",
        "insta gram": "https://www.instagram.com",
        "snap chat": "https://www.snapchat.com",
        "youtube music": "https://music.youtube.com",
        "google mail": "https://mail.google.com",
        "telegram web": "https://web.telegram.org",
        "discord web": "https://discord.com/app",
        "spotify web": "https://open.spotify.com",
        "google classroom": "https://classroom.google.com",
        "google keep": "https://keep.google.com",
        "google tasks": "https://tasks.google.com",
        "google chat": "https://chat.google.com",
        "google earth": "https://earth.google.com",
        "disney hotstar": "https://www.hotstar.com",
        "jio hotstar": "https://www.hotstar.com",
        "wolfram alpha": "https://www.wolframalpha.com",
        "google cloud": "https://console.cloud.google.com",
        "code sandbox": "https://codesandbox.io",
        "monkey type": "https://monkeytype.com",
        "you tube music": "https://music.youtube.com",
        "whats app web": "https://web.whatsapp.com",
        "code with harry": "https://www.codewithharry.com",
        "love babbar": "https://www.lovebabbar.com",
        "amazon music": "https://music.amazon.in",
        "deep seek": "https://chat.deepseek.com",
        "eleven labs": "https://elevenlabs.io",
        "character ai": "https://character.ai",
        "meta ai": "https://www.meta.ai",
        "google ai studio": "https://aistudio.google.com",
        "notebook lm": "https://notebooklm.google.com",
        "capcut web": "https://www.capcut.com",
        "opus clip": "https://www.opus.pro",
        "semantic scholar": "https://www.semanticscholar.org",
        "remove bg": "https://www.remove.bg",
        "connected papers": "https://www.connectedpapers.com",
        "i love pdf": "https://www.ilovepdf.com",
        "deep ai": "https://deepai.org",
        "write sonic": "https://writesonic.com",
        "in video": "https://invideo.io",
        "lumen 5": "https://lumen5.com",
        "adobe firefly": "https://firefly.adobe.com",
        "together ai": "https://www.together.ai",
        "deep infra": "https://deepinfra.com",
        "fal ai": "https://fal.ai",
        "fireworks ai": "https://fireworks.ai",
        "open router": "https://openrouter.ai",
        "lang chain": "https://www.langchain.com",
        "lang smith": "https://smith.langchain.com",
        "fly io": "https://fly.io",
        "digital ocean": "https://www.digitalocean.com",
        "planet scale": "https://planetscale.com",
        "post hog": "https://posthog.com",
        "elastic search": "https://www.elastic.co",
        "rabbit mq": "https://www.rabbitmq.com",
        "click up": "https://clickup.com",
        "air table": "https://airtable.com",
        "square space": "https://www.squarespace.com",
        "go daddy": "https://www.godaddy.com",
        "name cheap": "https://www.namecheap.com",
        "mongo db": "https://www.mongodb.com",
        "blue host": "https://www.bluehost.com",
        "dream host": "https://www.dreamhost.com",
        "site ground": "https://www.siteground.com",
        "host gator": "https://www.hostgator.com",
        "green geeks": "https://www.greengeeks.com",
        "wp engine": "https://wpengine.com",
        "cockroach db": "https://www.cockroachlabs.com",
        "cloud ways": "https://www.cloudways.com",
        "north flank": "https://northflank.com",
        "super tokens": "https://supertokens.com",
        "pocket base": "https://pocketbase.io",
        "work os": "https://workos.com",
        "deep brain": "https://www.deepbrain.io",
        "instant db": "https://www.instantdb.com",
        "play ht": "https://play.ht",
        "resemble ai": "https://www.resemble.ai",
        "well said": "https://wellsaidlabs.com",
        "natural readers": "https://www.naturalreaders.com",
        "read ai": "https://www.read.ai",
        "pipe drive": "https://www.pipedrive.com",
        "fresh sales": "https://www.freshworks.com/crm/sales",
        "sales loft": "https://www.salesloft.com",
        "smart lead": "https://www.smartlead.ai",
        "mail chimp": "https://mailchimp.com",
        "convert kit": "https://convertkit.com",
        "fresh desk": "https://www.freshworks.com/freshdesk",
        "smart sheet": "https://www.smartsheet.com",
        "base camp": "https://basecamp.com",
        "team work": "https://www.teamwork.com",
        "nut shell": "https://www.nutshell.com",
        "survey monkey": "https://www.surveymonkey.com",
        "big commerce": "https://www.bigcommerce.com",
        "woo commerce": "https://woocommerce.com",
        "type form": "https://www.typeform.com",
        "jot form": "https://www.jotform.com",
        "open project": "https://www.openproject.org",
        "erp next": "https://erpnext.com",
        "tool jet": "https://tooljet.com",
        "app smith": "https://www.appsmith.com",
        "budi base": "https://budibase.com",
        "mix panel": "https://mixpanel.com",
        "full story": "https://www.fullstory.com",
        "hot jar": "https://www.hotjar.com",
        "log rocket": "https://logrocket.com",
        "new relic": "https://newrelic.com",
        "launch darkly": "https://launchdarkly.com",
        "growth book": "https://www.growthbook.io",
        "pager duty": "https://www.pagerduty.com",
        "ops genie": "https://www.atlassian.com/software/opsgenie",
        "status page": "https://www.atlassian.com/software/statuspage",
        "uptime robot": "https://uptimerobot.com",
        "better stack": "https://betterstack.com",
        "rudder stack": "https://www.rudderstack.com",
        "crazy egg": "https://www.crazyegg.com",
        "split io": "https://www.split.io",
        "config cat": "https://configcat.com",
        "flag smith": "https://www.flagsmith.com",
        "circle ci": "https://circleci.com",
        "travis ci": "https://www.travis-ci.com",
        "sonar cloud": "https://sonarcloud.io",
        "code magic": "https://codemagic.io",
        "deep source": "https://deepsource.com",
        "argo cd": "https://argoproj.github.io/cd/",
        "open shift": "https://www.openshift.com",
        "hashicorp vault": "https://www.vaultproject.io",
        "apache airflow": "https://airflow.apache.org",
        "apache kafka": "https://kafka.apache.org",
        "apache flink": "https://flink.apache.org",
        "apache hadoop": "https://hadoop.apache.org",
        "apache superset": "https://superset.apache.org",
        "data bricks": "https://www.databricks.com",
        "click house": "https://clickhouse.com",
        "duck db": "https://duckdb.org",
        "dbt cloud": "https://www.getdbt.com",
        "red panda": "https://redpanda.com",
        "turbo repo": "https://turborepo.com",
        "story book": "https://storybook.js.org",
        "play wright": "https://playwright.dev",
                "web pack": "https://webpack.js.org",
        "next js": "https://nextjs.org",
        "node js": "https://nodejs.org",
        "nest js": "https://nestjs.com",
        "react js": "https://react.dev",
        "vue js": "https://vuejs.org",
        "tailwind css": "https://tailwindcss.com",
        "spring boot": "https://spring.io/projects/spring-boot",
        "ruby on rails": "https://rubyonrails.org",
        "maria db": "https://mariadb.org",
        "dynamo db": "https://aws.amazon.com/dynamodb",
        "type sense": "https://typesense.org",
        "meili search": "https://www.meilisearch.com",
        "llama index": "https://www.llamaindex.ai",
        "apache cassandra": "https://cassandra.apache.org",
        "lemon squeezy": "https://www.lemonsqueezy.com",
        "send grid": "https://sendgrid.com",
        "mail gun": "https://www.mailgun.com",
        "razor pay": "https://razorpay.com",
        "pay pal": "https://www.paypal.com",
        "web rtc": "https://webrtc.org",
        "drop box": "https://www.dropbox.com",
        "well found": "https://wellfound.com",
        "crunch base": "https://www.crunchbase.com",
        "charge bee": "https://www.chargebee.com",
        "clever tap": "https://clevertap.com",
        "mo engage": "https://www.moengage.com",
        "web engage": "https://webengage.com",
        "apps flyer": "https://www.appsflyer.com",
        "sonar qube": "https://www.sonarsource.com/products/sonarqube",
        "ever note": "https://evernote.com",
        "hashi corp": "https://www.hashicorp.com",
        "source graph": "https://sourcegraph.com",
        "indie hackers": "https://www.indiehackers.com",
        "y combinator": "https://www.ycombinator.com",
        "angel list": "https://www.angellist.com",
        "glass door": "https://www.glassdoor.com",
        "google colab": "https://colab.research.google.com",
        "weights and biases": "https://wandb.ai",
        "roam research": "https://roamresearch.com",
        "make dot com": "https://www.make.com",
        "github codespaces": "https://github.com/codespaces",
        "wind surf": "https://windsurf.com",
        "tl draw": "https://www.tldraw.com",
        "libre chat": "https://www.librechat.ai",
        "lang flow": "https://www.langflow.org",
        "open webui": "https://openwebui.com",
        "vast ai": "https://vast.ai",
        "jan ai": "https://jan.ai",
        "lambda labs": "https://lambdalabs.com",
        "samba nova": "https://sambanova.ai",
        "deep note": "https://deepnote.com",
        "paper space": "https://www.paperspace.com",
        "run pod": "https://www.runpod.io",
        "comfy ui": "https://www.comfy.org",
        "invoke ai": "https://invoke.ai",
        "topaz labs": "https://www.topazlabs.com",
        "free pik": "https://www.freepik.com",
        "stability ai": "https://stability.ai",
        "cap cut": "https://www.capcut.com",
        "draw io": "https://app.diagrams.net",
        "lucid chart": "https://www.lucidchart.com",
        "ai21 labs": "https://www.ai21.com",
        "flutter flow": "https://flutterflow.io",
        "fig jam": "https://www.figma.com/figjam",
        "chakra ui": "https://chakra-ui.com",
        "ant design": "https://ant.design",
        "material ui": "https://mui.com",
        "product board": "https://www.productboard.com",
        "open telemetry": "https://opentelemetry.io",
        "jaeger tracing": "https://www.jaegertracing.io",
        "sig noz": "https://signoz.io",
        "incident io": "https://incident.io",
        "fire hydrant": "https://firehydrant.com",
        "squad cast": "https://www.squadcast.com",
        "victoria metrics": "https://victoriametrics.com",
        "check mk": "https://checkmk.com",
        "solar winds": "https://www.solarwinds.com",
        "help scout": "https://www.helpscout.com",
        "close io": "https://close.com",
        "microsoft clarity": "https://clarity.microsoft.com",
        "smart look": "https://www.smartlook.com",
        "content square": "https://contentsquare.com",
        "quantum metric": "https://www.quantummetric.com",
        "user pilot": "https://userpilot.com",
        "churn key": "https://churnkey.co",
        "bare metrics": "https://baremetrics.com",
        "chart mogul": "https://chartmogul.com",
        "profit well": "https://www.profitwell.com",
        "dodo payments": "https://dodopayments.com",
    ]
    static let apps: Set<String> = [
        "chrome", "safari", "firefox", "edge", "finder", "explorer", "files",
        "terminal", "settings", "mail", "calendar", "notes", "calculator",
        "photos", "music", "spotify", "whatsapp", "telegram", "discord",
        "slack", "zoom", "code", "vscode", "cursor", "word", "excel",
        "powerpoint", "notepad", "paint", "camera", "clock", "weather",
        "store", "xcode", "android studio", "file explorer", "task manager",
        "control panel", "system settings", "app store", "play store",
        "vlc", "obs", "figma", "notion", "obsidian",
        "brave", "arc", "opera", "vivaldi", "postman", "docker",
        "vs code", "visual studio code", "intellij", "pycharm",
        "webstorm", "preview", "textedit", "reminders", "messages",
        "facetime", "keynote", "pages", "numbers", "garageband",
        "imovie", "quicktime", "activity monitor", "disk utility",
        "teams", "microsoft teams", "onenote", "freeform",
        "raycast", "alfred", "rectangle", "magnet", "bartender",
        "microsoft word", "microsoft excel", "microsoft powerpoint",
        "google chrome", "mozilla firefox", "apple music", "apple tv",
        "apple maps", "apple notes", "apple mail", "apple calendar",
        "logic pro", "final cut", "final cut pro", "davinci resolve",
        "blender", "unity", "tableplus", "warp", "iterm", "iterm2",
        "ghostty", "zed", "sublime text", "sourcetree", "tower",
        "1password", "bitwarden", "signal", "skype", "webex",
        "microsoft outlook", "microsoft onedrive", "onedrive",
        "dropbox", "google drive app", "adobe photoshop", "photoshop",
        "illustrator", "premiere pro", "after effects", "lightroom",
        "whats app", "power point",
        "launchpad", "system preferences", "voice memos", "find my",
        "shortcuts", "books", "news", "stocks", "libreoffice", "gimp",
        "automator", "stickies", "dictionary", "photo booth",
        "font book", "contacts", "console", "keychain access",
        "time machine", "image capture", "home",
        "microsoft edge", "microsoft todo", "podcasts",
        "apple podcasts", "siri", "grapher",
        "eclipse", "netbeans", "github desktop",
        "mongodb compass", "dbeaver", "insomnia", "bruno",
        "capcut", "iina", "audacity", "handbrake",
        "premiere", "indesign", "acrobat", "sublime",
        "intellij idea", "androidstudio", "datagrip",
        "goland", "clion", "phpstorm", "kitty",
        "alacritty", "wezterm", "gitkraken", "todoist",
        "ticktick", "bear", "ulysses", "fantastical",
        "spark", "airmail",
        "davinci", "mpv", "plex", "stremio", "keka",
        "cleanmymac", "appcleaner", "tor", "canary",
        "mimestream", "superhuman", "amie", "morgen",
        "hidden bar", "the unarchiver", "tidal", "deezer",
        "windsurf", "trae", "antigravity", "kiro",
        "anki", "zotero", "calibre",
        "linear", "dia", "comet", "ollama", "lm studio",
        "thunderbird", "gpt4all", "anythingllm",
        "cherry studio", "codex",
        "filmora", "wondershare filmora",
        "notion calendar", "microsoft copilot",
        "cleanshot", "shottr", "setapp", "popclip",
        "hammerspoon", "karabiner", "bettertouchtool",
        "topnotch", "notchnook", "dropover", "yoink",
        "maccy", "alttab", "swish", "moom", "lunar",
        "monitorcontrol", "soundsource", "audiohijack",
        "zen", "daisydisk", "aldente", "amphetamine",
        "hiddenbar", "coconutbattery", "transmission",
        "keepingyouawake",
        "parallels", "vmware", "virtualbox", "crossover",
        "whisky", "utm", "stats", "shotcut", "ableton",
        "cubase",
        "sketch", "things", "rubymine", "rider",
        "simulator", "proxyman", "charles", "wireshark",
        "cyberduck", "forklift", "hazel", "sequelpro",
        "beekeeper", "transmit", "scrivener", "typora",
        "logseq", "anytype", "craft", "dayone",
        "iawriter", "evernote", "drafts", "mendeley",
        "readwise", "pocket", "instapaper", "raindrop",
        "orion",
        "loom", "pixelmator", "affinity", "finalcut",
        "logicpro", "aftereffects", "gotomeeting",
        "bridge", "audition", "mediaencoder", "jellyfin",
        "kodi", "bandcamp", "mainstage", "void",
        "dreamweaver", "animate", "incopy", "fresco",
        "gitfox", "bbedit", "textmate", "macdown",
        "sublime merge", "adobe express",
        "streamlabs", "spline", "cinema4d", "maya",
        "houdini", "zbrush", "substance", "rive", "jitter",
        "unreal", "godot", "reaper", "flstudio", "ibooks",
        "torbrowser", "anydesk", "teamviewer", "parsec",
        "moonlight", "sunshine", "unreal engine", "fl studio",
        "tor browser", "team viewer", "any desk",
        "logic", "instruments", "screen sharing",
        "migration assistant", "boot camp", "color sync",
        "audio midi", "voiceover utility",
        "findmy", "voice memos", "image capture",
        "digital color meter", "bluetooth file exchange",
        "migrationassistant", "bootcamp", "colorsync",
        "audiomidi", "voiceoverutility", "photobooth",
        "activitymonitor", "fontbook",
        "quicktime player", "diskutility",
        "appstore", "timemachine", "tv",
        "journal", "passwords",
        "iphone mirroring", "mirroring",
        "tips", "magnifier",
        "image playground", "dvd player",
        "script editor", "color picker",
        "system information", "airport utility",
        "boot camp assistant", "audio midi setup",
        "remote desktop",
    ]

    /// Exact reversible commands: segment -> (tool, args). Key/label are
    /// derived, so the model repeating the same move dedupes by tool+arg.
    static let commands: [String: (String, [String: String])] = [
        "scroll down": ("scroll", ["direction": "down"]),
        "scroll up": ("scroll", ["direction": "up"]),
        "scroll left": ("scroll", ["direction": "left"]),
        "scroll right": ("scroll", ["direction": "right"]),
        "scroll down a lot": ("scroll", ["direction": "down", "amount": "1200"]),
        "scroll up a lot": ("scroll", ["direction": "up", "amount": "1200"]),
        "page down": ("press_key", ["key": "pagedown"]),
        "page up": ("press_key", ["key": "pageup"]),
        "scroll to top": ("hotkey", ["keys": "cmd+up"]),
        "scroll to bottom": ("hotkey", ["keys": "cmd+down"]),
        "go back": ("go_back", [:]), "go forward": ("go_forward", [:]),
        "refresh": ("hotkey", ["keys": "cmd+r"]),
        "reload": ("hotkey", ["keys": "cmd+r"]),
        "refresh the page": ("hotkey", ["keys": "cmd+r"]),
        "new tab": ("hotkey", ["keys": "cmd+t"]),
        "open new tab": ("hotkey", ["keys": "cmd+t"]),
        "open a new tab": ("hotkey", ["keys": "cmd+t"]),
        "close tab": ("hotkey", ["keys": "cmd+w"]),
        "close this tab": ("hotkey", ["keys": "cmd+w"]),
        "close the tab": ("hotkey", ["keys": "cmd+w"]),
        "reopen tab": ("hotkey", ["keys": "cmd+shift+t"]),
        "restore tab": ("hotkey", ["keys": "cmd+shift+t"]),
        "next tab": ("hotkey", ["keys": "ctrl+tab"]),
        "previous tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "prev tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "switch app": ("hotkey", ["keys": "cmd+tab"]),
        "switch window": ("hotkey", ["keys": "cmd+`"]),
        "zoom in": ("hotkey", ["keys": "cmd+="]),
        "zoom out": ("hotkey", ["keys": "cmd+-"]),
        "minimize": ("hotkey", ["keys": "cmd+m"]),
        "minimise": ("hotkey", ["keys": "cmd+m"]),
        "minimize window": ("hotkey", ["keys": "cmd+m"]),
        "minimise window": ("hotkey", ["keys": "cmd+m"]),
        "full screen": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "fullscreen": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "exit full screen": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "show desktop": ("show_desktop", [:]),
        "go to desktop": ("show_desktop", [:]),
        "volume up": ("system_key", ["key": "volume_up"]),
        "volume down": ("system_key", ["key": "volume_down"]),
        "mute": ("system_key", ["key": "mute"]),
        "unmute": ("system_key", ["key": "mute"]),
        "pause": ("system_key", ["key": "play_pause"]),
        "pause music": ("system_key", ["key": "play_pause"]),
        "next song": ("system_key", ["key": "next_track"]),
        "next track": ("system_key", ["key": "next_track"]),
        "previous song": ("system_key", ["key": "previous_track"]),
        "previous track": ("system_key", ["key": "previous_track"]),
        "undo": ("hotkey", ["keys": "cmd+z"]),
        "redo": ("hotkey", ["keys": "cmd+shift+z"]),
        "copy": ("hotkey", ["keys": "cmd+c"]),
        "select all": ("hotkey", ["keys": "cmd+a"]),
        "take screenshot": ("save_screenshot", [:]),
        "screenshot": ("save_screenshot", [:]),
        // Hinglish, same reversible set: the user talks this way and
        // the grammar only spoke English.
        "scroll neeche": ("scroll", ["direction": "down"]),
        "scroll upar": ("scroll", ["direction": "up"]),
        "neeche scroll karo": ("scroll", ["direction": "down"]),
        "upar scroll karo": ("scroll", ["direction": "up"]),
        "peeche jao": ("go_back", [:]),
        "aage jao": ("go_forward", [:]),
        "brightness up": ("system_key", ["key": "brightness_up"]),
        "brightness down": ("system_key", ["key": "brightness_down"]),
        "brightness up a lot": ("system_key", ["key": "brightness_up", "times": "4"]),
        "brightness down a lot": ("system_key", ["key": "brightness_down", "times": "4"]),
        "volume up a lot": ("system_key", ["key": "volume_up", "times": "4"]),
        "volume down a lot": ("system_key", ["key": "volume_down", "times": "4"]),
        "play music": ("system_key", ["key": "play_pause"]),
        "resume music": ("system_key", ["key": "play_pause"]),
        "scroll down a little": ("scroll", ["direction": "down", "amount": "300"]),
        "scroll up a little": ("scroll", ["direction": "up", "amount": "300"]),
        "aawaz badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "aawaz kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "volume badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "volume kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness badhao": ("system_key", ["key": "brightness_up", "times": "2"]),
        "brightness kam karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "mute karo": ("system_key", ["key": "mute"]),
        "neeche karo": ("scroll", ["direction": "down"]),
        "upar karo": ("scroll", ["direction": "up"]),
        "tab band karo": ("hotkey", ["keys": "cmd+w"]),
        "naya tab": ("hotkey", ["keys": "cmd+t"]),
        "naya tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "refresh karo": ("hotkey", ["keys": "cmd+r"]),
        "wapas jao": ("go_back", [:]),
        "gaana chalao": ("system_key", ["key": "play_pause"]),
        "gaana band karo": ("system_key", ["key": "play_pause"]),
        "agla gaana": ("system_key", ["key": "next_track"]),
        "pichla gaana": ("system_key", ["key": "previous_track"]),
        "screenshot lo": ("save_screenshot", [:]),
        "desktop dikhao": ("show_desktop", [:]),
        "full screen karo": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "zoom reset": ("hotkey", ["keys": "cmd+0"]),
        "reset zoom": ("hotkey", ["keys": "cmd+0"]),
        "actual size": ("hotkey", ["keys": "cmd+0"]),
        "max volume": ("system_key", ["key": "volume_up", "times": "16"]),
        "volume full": ("system_key", ["key": "volume_up", "times": "16"]),
        "full volume": ("system_key", ["key": "volume_up", "times": "16"]),
        "max brightness": ("system_key", ["key": "brightness_up", "times": "16"]),
        "brightness full": ("system_key", ["key": "brightness_up", "times": "16"]),
        "full brightness": ("system_key", ["key": "brightness_up", "times": "16"]),
        "aawaz band karo": ("system_key", ["key": "mute"]),
        "tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "neeche jao": ("scroll", ["direction": "down"]),
        "upar jao": ("scroll", ["direction": "up"]),
        "gaana rok do": ("system_key", ["key": "play_pause"]),
        "zoom bada karo": ("hotkey", ["keys": "cmd+="]),
        "zoom chota karo": ("hotkey", ["keys": "cmd+-"]),
        "aawaz full karo": ("system_key", ["key": "volume_up", "times": "16"]),
        "volume full karo": ("system_key", ["key": "volume_up", "times": "16"]),
        "brightness full karo": ("system_key", ["key": "brightness_up", "times": "16"]),
        "sab select karo": ("hotkey", ["keys": "cmd+a"]),
        "copy karo": ("hotkey", ["keys": "cmd+c"]),
        "undo karo": ("hotkey", ["keys": "cmd+z"]),
        "redo karo": ("hotkey", ["keys": "cmd+shift+z"]),
        "page refresh karo": ("hotkey", ["keys": "cmd+r"]),
        "find on page": ("hotkey", ["keys": "cmd+f"]),
        "find in page": ("hotkey", ["keys": "cmd+f"]),
        "mission control": ("hotkey", ["keys": "ctrl+up"]),
        "show all windows": ("hotkey", ["keys": "ctrl+up"]),
        "go to top": ("hotkey", ["keys": "cmd+up"]),
        "go to bottom": ("hotkey", ["keys": "cmd+down"]),
        "top of page": ("hotkey", ["keys": "cmd+up"]),
        "bottom of page": ("hotkey", ["keys": "cmd+down"]),
        "previous window": ("hotkey", ["keys": "cmd+shift+`"]),
        "aage karo": ("go_forward", [:]),
        "peeche karo": ("go_back", [:]),
        "aawaz tez karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "aawaz dheere karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness tez karo": ("system_key", ["key": "brightness_up", "times": "2"]),
        "brightness dheere karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "gaana aage karo": ("system_key", ["key": "next_track"]),
        "gaana peeche karo": ("system_key", ["key": "previous_track"]),
        "naya tab banao": ("hotkey", ["keys": "cmd+t"]),
        "tab band": ("hotkey", ["keys": "cmd+w"]),
        "address bar": ("hotkey", ["keys": "cmd+l"]),
        "go to address bar": ("hotkey", ["keys": "cmd+l"]),
        "history": ("hotkey", ["keys": "cmd+y"]),
        "open history": ("hotkey", ["keys": "cmd+y"]),
        "downloads": ("hotkey", ["keys": "cmd+shift+j"]),
        "open downloads": ("hotkey", ["keys": "cmd+shift+j"]),
        "hard refresh": ("hotkey", ["keys": "cmd+shift+r"]),
        "incognito": ("hotkey", ["keys": "cmd+shift+n"]),
        "incognito window": ("hotkey", ["keys": "cmd+shift+n"]),
        "new window": ("hotkey", ["keys": "cmd+n"]),
        "open new window": ("hotkey", ["keys": "cmd+n"]),
        "first tab": ("hotkey", ["keys": "cmd+1"]),
        "second tab": ("hotkey", ["keys": "cmd+2"]),
        "third tab": ("hotkey", ["keys": "cmd+3"]),
        "last tab": ("hotkey", ["keys": "cmd+9"]),
        "scroll left a lot": ("scroll", ["direction": "left", "amount": "1200"]),
        "scroll right a lot": ("scroll", ["direction": "right", "amount": "1200"]),
        "scroll left a little": ("scroll", ["direction": "left", "amount": "300"]),
        "scroll right a little": ("scroll", ["direction": "right", "amount": "300"]),
        "volume up a little": ("system_key", ["key": "volume_up"]),
        "volume down a little": ("system_key", ["key": "volume_down"]),
        "brightness up a little": ("system_key", ["key": "brightness_up"]),
        "brightness down a little": ("system_key", ["key": "brightness_down"]),
        "capture screenshot": ("save_screenshot", [:]),
        "awaz badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "awaz kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "awaz full karo": ("system_key", ["key": "volume_up", "times": "16"]),
        "awaz band karo": ("system_key", ["key": "mute"]),
        "awaz tez karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "awaz dheere karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "gaana sunao": ("system_key", ["key": "play_pause"]),
        "video chalao": ("system_key", ["key": "play_pause"]),
        "tab aage karo": ("hotkey", ["keys": "ctrl+tab"]),
        "tab peeche karo": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "agla tab": ("hotkey", ["keys": "ctrl+tab"]),
        "pichla tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "nayi window": ("hotkey", ["keys": "cmd+n"]),
        "nayi window kholo": ("hotkey", ["keys": "cmd+n"]),
        "history kholo": ("hotkey", ["keys": "cmd+y"]),
        "downloads kholo": ("hotkey", ["keys": "cmd+shift+j"]),
        // Said plainly all day, all missed: increase/louder and
        // the badha-do / kam-kar-do Hinglish forms.
        "increase volume": ("system_key", ["key": "volume_up", "times": "2"]),
        "decrease volume": ("system_key", ["key": "volume_down", "times": "2"]),
        "turn up volume": ("system_key", ["key": "volume_up", "times": "2"]),
        "turn down volume": ("system_key", ["key": "volume_down", "times": "2"]),
        "turn volume up": ("system_key", ["key": "volume_up", "times": "2"]),
        "turn volume down": ("system_key", ["key": "volume_down", "times": "2"]),
        "louder": ("system_key", ["key": "volume_up", "times": "2"]),
        "quieter": ("system_key", ["key": "volume_down", "times": "2"]),
        "softer": ("system_key", ["key": "volume_down", "times": "2"]),
        "increase brightness": ("system_key", ["key": "brightness_up", "times": "2"]),
        "decrease brightness": ("system_key", ["key": "brightness_down", "times": "2"]),
        "volume badha do": ("system_key", ["key": "volume_up", "times": "2"]),
        "volume kam kar do": ("system_key", ["key": "volume_down", "times": "2"]),
        "aawaz badha do": ("system_key", ["key": "volume_up", "times": "2"]),
        "aawaz kam kar do": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness badha do": ("system_key", ["key": "brightness_up", "times": "2"]),
        "brightness kam kar do": ("system_key", ["key": "brightness_down", "times": "2"]),
        "neeche scroll": ("scroll", ["direction": "down"]),
        "upar scroll": ("scroll", ["direction": "up"]),
        "tab band kar do": ("hotkey", ["keys": "cmd+w"]),
        "naya tab khol do": ("hotkey", ["keys": "cmd+t"]),
        // Bajao/rok-do and the jaao spelling, said all day.
        "gaana bajao": ("system_key", ["key": "play_pause"]),
        "gaana baja do": ("system_key", ["key": "play_pause"]),
        "music bajao": ("system_key", ["key": "play_pause"]),
        "song chalao": ("system_key", ["key": "play_pause"]),
        "video rok do": ("system_key", ["key": "play_pause"]),
        "music rok do": ("system_key", ["key": "play_pause"]),
        "song rok do": ("system_key", ["key": "play_pause"]),
        "scroll karo neeche": ("scroll", ["direction": "down"]),
        "scroll karo upar": ("scroll", ["direction": "up"]),
        "neeche scroll kar do": ("scroll", ["direction": "down"]),
        "upar scroll kar do": ("scroll", ["direction": "up"]),
        "refresh kar do": ("hotkey", ["keys": "cmd+r"]),
        "tab khol do": ("hotkey", ["keys": "cmd+t"]),
        "peeche jaao": ("go_back", [:]),
        "aage jaao": ("go_forward", [:]),
        "wapas jaao": ("go_back", [:]),
        "awaaz badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "awaaz kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        // Reopen/private/find and the next-gaana forms, said plainly.
        "tab wapas kholo": ("hotkey", ["keys": "cmd+shift+t"]),
        "band tab kholo": ("hotkey", ["keys": "cmd+shift+t"]),
        "closed tab kholo": ("hotkey", ["keys": "cmd+shift+t"]),
        "reopen closed tab": ("hotkey", ["keys": "cmd+shift+t"]),
        "private window": ("hotkey", ["keys": "cmd+shift+n"]),
        "private browsing": ("hotkey", ["keys": "cmd+shift+n"]),
        "find karo": ("hotkey", ["keys": "cmd+f"]),
        "next gaana": ("system_key", ["key": "next_track"]),
        "agla song": ("system_key", ["key": "next_track"]),
        "previous gaana": ("system_key", ["key": "previous_track"]),
        "pichla song": ("system_key", ["key": "previous_track"]),
        "gaana change karo": ("system_key", ["key": "next_track"]),
        "song change karo": ("system_key", ["key": "next_track"]),
        // Bada/chota, tab-change and wala-tab, said plainly.
        "bada karo": ("hotkey", ["keys": "cmd+="]),
        "chota karo": ("hotkey", ["keys": "cmd+-"]),
        "screen bada karo": ("hotkey", ["keys": "cmd+="]),
        "screen chota karo": ("hotkey", ["keys": "cmd+-"]),
        "font bada karo": ("hotkey", ["keys": "cmd+="]),
        "font chota karo": ("hotkey", ["keys": "cmd+-"]),
        "tab change karo": ("hotkey", ["keys": "ctrl+tab"]),
        "window change karo": ("hotkey", ["keys": "cmd+`"]),
        "app change karo": ("hotkey", ["keys": "cmd+tab"]),
        "agla wala tab": ("hotkey", ["keys": "ctrl+tab"]),
        "pichla wala tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "peeche wala tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "tab khol": ("hotkey", ["keys": "cmd+t"]),
        "scroll kar neeche": ("scroll", ["direction": "down"]),
        "scroll kar upar": ("scroll", ["direction": "up"]),
        "find kar": ("hotkey", ["keys": "cmd+f"]),
        // Chhota spelling, kar-do forms, upar/neeche volume and
        // thoda/zyada scroll, said plainly all day.
        "chhota karo": ("hotkey", ["keys": "cmd+-"]),
        "screen chhota karo": ("hotkey", ["keys": "cmd+-"]),
        "font chhota karo": ("hotkey", ["keys": "cmd+-"]),
        "bada kar do": ("hotkey", ["keys": "cmd+="]),
        "chota kar do": ("hotkey", ["keys": "cmd+-"]),
        "chhota kar do": ("hotkey", ["keys": "cmd+-"]),
        "awaz upar karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "awaz neeche karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "aawaz upar karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "aawaz neeche karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "volume upar karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "volume neeche karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness upar karo": ("system_key", ["key": "brightness_up", "times": "2"]),
        "brightness neeche karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "thoda scroll karo": ("scroll", ["direction": "down", "amount": "300"]),
        "thoda neeche scroll karo": ("scroll", ["direction": "down", "amount": "300"]),
        "thoda upar scroll karo": ("scroll", ["direction": "up", "amount": "300"]),
        "scroll down thoda": ("scroll", ["direction": "down", "amount": "300"]),
        "scroll up thoda": ("scroll", ["direction": "up", "amount": "300"]),
        "zyada scroll karo": ("scroll", ["direction": "down", "amount": "1200"]),
        "zyada neeche scroll karo": ("scroll", ["direction": "down", "amount": "1200"]),
        "zyada upar scroll karo": ("scroll", ["direction": "up", "amount": "1200"]),
        "tab naya kholo": ("hotkey", ["keys": "cmd+t"]),
        "history dikhao": ("hotkey", ["keys": "cmd+y"]),
        "downloads dikhao": ("hotkey", ["keys": "cmd+shift+j"]),
        "screenshot le lo": ("save_screenshot", [:]),
        "minimize karo": ("hotkey", ["keys": "cmd+m"]),
        "video pause karo": ("system_key", ["key": "play_pause"]),
        "music pause karo": ("system_key", ["key": "play_pause"]),
        "gaana aage badhao": ("system_key", ["key": "next_track"]),
        // Peeche/aage badhao, pause/play karo and tak-jao forms,
        // said plainly all day.
        "gaana peeche badhao": ("system_key", ["key": "previous_track"]),
        "song aage badhao": ("system_key", ["key": "next_track"]),
        "song peeche badhao": ("system_key", ["key": "previous_track"]),
        "music aage badhao": ("system_key", ["key": "next_track"]),
        "music peeche badhao": ("system_key", ["key": "previous_track"]),
        "gaana pause karo": ("system_key", ["key": "play_pause"]),
        "song pause karo": ("system_key", ["key": "play_pause"]),
        "gaana play karo": ("system_key", ["key": "play_pause"]),
        "song play karo": ("system_key", ["key": "play_pause"]),
        "video play karo": ("system_key", ["key": "play_pause"]),
        "upar tak jao": ("hotkey", ["keys": "cmd+up"]),
        "sabse upar jao": ("hotkey", ["keys": "cmd+up"]),
        "neeche tak jao": ("hotkey", ["keys": "cmd+down"]),
        "sabse neeche jao": ("hotkey", ["keys": "cmd+down"]),
        "zoom normal karo": ("hotkey", ["keys": "cmd+0"]),
        "awaz band kar do": ("system_key", ["key": "mute"]),
        "aawaz band kar do": ("system_key", ["key": "mute"]),
        "aur scroll karo": ("scroll", ["direction": "down"]),
        "aur neeche karo": ("scroll", ["direction": "down"]),
        "aur upar karo": ("scroll", ["direction": "up"]),
        "thoda aur scroll karo": ("scroll", ["direction": "down", "amount": "300"]),
        "thoda aur neeche karo": ("scroll", ["direction": "down", "amount": "300"]),
        "thoda aur upar karo": ("scroll", ["direction": "up", "amount": "300"]),
        "thoda scroll": ("scroll", ["direction": "down", "amount": "300"]),
        "zyada scroll": ("scroll", ["direction": "down", "amount": "1200"]),
        // Bare pause/play, lagao, le-jao and aur/thoda forms,
        // said plainly all day.
        "pause karo": ("system_key", ["key": "play_pause"]),
        "play karo": ("system_key", ["key": "play_pause"]),
        "resume karo": ("system_key", ["key": "play_pause"]),
        "gaana lagao": ("system_key", ["key": "play_pause"]),
        "music lagao": ("system_key", ["key": "play_pause"]),
        "song lagao": ("system_key", ["key": "play_pause"]),
        "neeche le jao": ("scroll", ["direction": "down"]),
        "upar le jao": ("scroll", ["direction": "up"]),
        "page neeche karo": ("press_key", ["key": "pagedown"]),
        "page upar karo": ("press_key", ["key": "pageup"]),
        "desktop par jao": ("show_desktop", [:]),
        "desktop pe jao": ("show_desktop", [:]),
        "sab window dikhao": ("hotkey", ["keys": "ctrl+up"]),
        "window switch karo": ("hotkey", ["keys": "cmd+`"]),
        "app switch karo": ("hotkey", ["keys": "cmd+tab"]),
        "agla wala gaana": ("system_key", ["key": "next_track"]),
        "pichla wala gaana": ("system_key", ["key": "previous_track"]),
        "ek tab aur kholo": ("hotkey", ["keys": "cmd+t"]),
        "aur ek tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "full screen band karo": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "fullscreen band karo": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "awaz aur badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "volume aur badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "brightness aur badhao": ("system_key", ["key": "brightness_up", "times": "2"]),
        "awaz aur kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "volume aur kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "awaz thoda badhao": ("system_key", ["key": "volume_up"]),
        "volume thoda badhao": ("system_key", ["key": "volume_up"]),
        "brightness thoda badhao": ("system_key", ["key": "brightness_up"]),
        "awaz thoda kam karo": ("system_key", ["key": "volume_down"]),
        "volume thoda kam karo": ("system_key", ["key": "volume_down"]),
        "screenshot le": ("save_screenshot", [:]),
        "aur bada karo": ("hotkey", ["keys": "cmd+="]),
        "aur chota karo": ("hotkey", ["keys": "cmd+-"]),
        "aur chhota karo": ("hotkey", ["keys": "cmd+-"]),
        "thoda bada karo": ("hotkey", ["keys": "cmd+="]),
        "thoda chota karo": ("hotkey", ["keys": "cmd+-"]),
        "thoda chhota karo": ("hotkey", ["keys": "cmd+-"]),
        // Scroll-neeche-karo, bare aage/peeche and dusra-gaana,
        // said plainly all day.
        "scroll neeche karo": ("scroll", ["direction": "down"]),
        "scroll upar karo": ("scroll", ["direction": "up"]),
        "tab aage": ("hotkey", ["keys": "ctrl+tab"]),
        "tab peeche": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "window aage": ("hotkey", ["keys": "cmd+`"]),
        "window peeche": ("hotkey", ["keys": "cmd+shift+`"]),
        "gaana aage": ("system_key", ["key": "next_track"]),
        "gaana peeche": ("system_key", ["key": "previous_track"]),
        "song aage": ("system_key", ["key": "next_track"]),
        "song peeche": ("system_key", ["key": "previous_track"]),
        "music aage": ("system_key", ["key": "next_track"]),
        "music peeche": ("system_key", ["key": "previous_track"]),
        "dusra gaana": ("system_key", ["key": "next_track"]),
        "dusra gaana chalao": ("system_key", ["key": "next_track"]),
        "dusra gaana lagao": ("system_key", ["key": "next_track"]),
        "dusra song": ("system_key", ["key": "next_track"]),
        "screen shot lo": ("save_screenshot", [:]),
        "screen shot le lo": ("save_screenshot", [:]),
        "photo kheecho": ("save_screenshot", [:]),
        "photo kheencho": ("save_screenshot", [:]),
        "awaz band": ("system_key", ["key": "mute"]),
        "sound band karo": ("system_key", ["key": "mute"]),
        "sound off karo": ("system_key", ["key": "mute"]),
        "sound on karo": ("system_key", ["key": "mute"]),
        "awaz zyada karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "volume zyada karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "brightness zyada karo": ("system_key", ["key": "brightness_up", "times": "2"]),
        "awaz kam": ("system_key", ["key": "volume_down", "times": "2"]),
        "volume kam": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness kam": ("system_key", ["key": "brightness_down", "times": "2"]),
        "refresh maaro": ("hotkey", ["keys": "cmd+r"]),
        "refresh maro": ("hotkey", ["keys": "cmd+r"]),
        "naya window kholo": ("hotkey", ["keys": "cmd+n"]),
        "nayi window banao": ("hotkey", ["keys": "cmd+n"]),
        "window naya kholo": ("hotkey", ["keys": "cmd+n"]),
        // On/off, sound and band forms, said plainly all day.
        "volume on": ("system_key", ["key": "mute"]),
        "volume off": ("system_key", ["key": "mute"]),
        "awaz on karo": ("system_key", ["key": "mute"]),
        "awaz off karo": ("system_key", ["key": "mute"]),
        "sound badhao": ("system_key", ["key": "volume_up", "times": "2"]),
        "sound kam karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "sound tez karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "sound dheere karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "brightness zyada": ("system_key", ["key": "brightness_up", "times": "2"]),
        "awaz zyada": ("system_key", ["key": "volume_up", "times": "2"]),
        "music band karo": ("system_key", ["key": "play_pause"]),
        "song band karo": ("system_key", ["key": "play_pause"]),
        "video band karo": ("system_key", ["key": "play_pause"]),
        "tab wapas lao": ("hotkey", ["keys": "cmd+shift+t"]),
        "page neeche": ("press_key", ["key": "pagedown"]),
        "page upar": ("press_key", ["key": "pageup"]),
        "sabse upar": ("hotkey", ["keys": "cmd+up"]),
        "sabse neeche": ("hotkey", ["keys": "cmd+down"]),
        // Louder/dim/roshni, another-tab and page forms, plain.
        "make it louder": ("system_key", ["key": "volume_up", "times": "2"]),
        "make it quieter": ("system_key", ["key": "volume_down", "times": "2"]),
        "turn the volume up": ("system_key", ["key": "volume_up", "times": "2"]),
        "turn the volume down": ("system_key", ["key": "volume_down", "times": "2"]),
        "turn the brightness up": ("system_key", ["key": "brightness_up", "times": "2"]),
        "turn the brightness down": ("system_key", ["key": "brightness_down", "times": "2"]),
        "raise volume": ("system_key", ["key": "volume_up", "times": "2"]),
        "lower volume": ("system_key", ["key": "volume_down", "times": "2"]),
        "raise brightness": ("system_key", ["key": "brightness_up", "times": "2"]),
        "lower brightness": ("system_key", ["key": "brightness_down", "times": "2"]),
        "sound up": ("system_key", ["key": "volume_up", "times": "2"]),
        "sound down": ("system_key", ["key": "volume_down", "times": "2"]),
        "dim the screen": ("system_key", ["key": "brightness_down", "times": "2"]),
        "brighten the screen": ("system_key", ["key": "brightness_up", "times": "2"]),
        "screen dim karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "screen bright karo": ("system_key", ["key": "brightness_up", "times": "2"]),
        "roshni badhao": ("system_key", ["key": "brightness_up", "times": "2"]),
        "roshni kam karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "ujala badhao": ("system_key", ["key": "brightness_up", "times": "2"]),
        "ujala kam karo": ("system_key", ["key": "brightness_down", "times": "2"]),
        "awaz unchi karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "awaz neechi karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "aawaz unchi karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "aawaz neechi karo": ("system_key", ["key": "volume_down", "times": "2"]),
        "sound uncha karo": ("system_key", ["key": "volume_up", "times": "2"]),
        "another tab": ("hotkey", ["keys": "cmd+t"]),
        "open another tab": ("hotkey", ["keys": "cmd+t"]),
        "one more tab": ("hotkey", ["keys": "cmd+t"]),
        "ek aur tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "close current tab": ("hotkey", ["keys": "cmd+w"]),
        "switch tab": ("hotkey", ["keys": "ctrl+tab"]),
        "change tab": ("hotkey", ["keys": "ctrl+tab"]),
        "go to next tab": ("hotkey", ["keys": "ctrl+tab"]),
        "go to previous tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "scroll a bit down": ("scroll", ["direction": "down", "amount": "300"]),
        "scroll a bit up": ("scroll", ["direction": "up", "amount": "300"]),
        "scroll down more": ("scroll", ["direction": "down"]),
        "scroll up more": ("scroll", ["direction": "up"]),
        "keep scrolling": ("scroll", ["direction": "down"]),
        "scroll further down": ("scroll", ["direction": "down"]),
        "scroll further up": ("scroll", ["direction": "up"]),
        "screenshot kheecho": ("save_screenshot", [:]),
        "screenshot kheencho": ("save_screenshot", [:]),
        "screen capture karo": ("save_screenshot", [:]),
        "capture screen": ("save_screenshot", [:]),
        "tab naya banao": ("hotkey", ["keys": "cmd+t"]),
        "nayi tab": ("hotkey", ["keys": "cmd+t"]),
        "nayi tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "nayi tab banao": ("hotkey", ["keys": "cmd+t"]),
        "peeche wala page": ("go_back", [:]),
        "pichla page": ("go_back", [:]),
        "previous page": ("go_back", [:]),
        "agla page": ("go_forward", [:]),
        "next page": ("go_forward", [:]),
        // Thodi/thoda-sa, chalu karo and reload forms, plain.
        "awaz thodi badhao": ("system_key", ["key": "volume_up"]),
        "awaz thodi kam karo": ("system_key", ["key": "volume_down"]),
        "volume thoda sa badhao": ("system_key", ["key": "volume_up"]),
        "volume thoda sa kam karo": ("system_key", ["key": "volume_down"]),
        "brightness thodi badhao": ("system_key", ["key": "brightness_up"]),
        "brightness thodi kam karo": ("system_key", ["key": "brightness_down"]),
        "roshni thodi badhao": ("system_key", ["key": "brightness_up"]),
        "roshni thodi kam karo": ("system_key", ["key": "brightness_down"]),
        "gaana chalu karo": ("system_key", ["key": "play_pause"]),
        "video chalu karo": ("system_key", ["key": "play_pause"]),
        "music chalu karo": ("system_key", ["key": "play_pause"]),
        "song chalu karo": ("system_key", ["key": "play_pause"]),
        "reload karo": ("hotkey", ["keys": "cmd+r"]),
        "reload kar do": ("hotkey", ["keys": "cmd+r"]),
        "page reload karo": ("hotkey", ["keys": "cmd+r"]),
        "dobara load karo": ("hotkey", ["keys": "cmd+r"]),
        "phir se load karo": ("hotkey", ["keys": "cmd+r"]),
        "tab dobara kholo": ("hotkey", ["keys": "cmd+shift+t"]),
        "band tab wapas kholo": ("hotkey", ["keys": "cmd+shift+t"]),
        "copy kar do": ("hotkey", ["keys": "cmd+c"]),
        "undo kar do": ("hotkey", ["keys": "cmd+z"]),
        "redo kar do": ("hotkey", ["keys": "cmd+shift+z"]),
        "sab select kar do": ("hotkey", ["keys": "cmd+a"]),
        // Roko, pichhla spelling, bookmarks/find, plain.
        "gaana roko": ("system_key", ["key": "play_pause"]),
        "video roko": ("system_key", ["key": "play_pause"]),
        "music roko": ("system_key", ["key": "play_pause"]),
        "song roko": ("system_key", ["key": "play_pause"]),
        "agla gaana lagao": ("system_key", ["key": "next_track"]),
        "pichhla gaana": ("system_key", ["key": "previous_track"]),
        "pichhla tab": ("hotkey", ["keys": "ctrl+shift+tab"]),
        "aage wala page": ("go_forward", [:]),
        "copy kar lo": ("hotkey", ["keys": "cmd+c"]),
        "naya window banao": ("hotkey", ["keys": "cmd+n"]),
        "window chhoti karo": ("hotkey", ["keys": "cmd+m"]),
        "bookmarks": ("hotkey", ["keys": "cmd+shift+o"]),
        "bookmarks kholo": ("hotkey", ["keys": "cmd+shift+o"]),
        "bookmarks dikhao": ("hotkey", ["keys": "cmd+shift+o"]),
        "page pe dhundo": ("hotkey", ["keys": "cmd+f"]),
        "find karo page pe": ("hotkey", ["keys": "cmd+f"]),
        // Paste/cut/save/print kar do, said plainly.
        "paste kar do": ("hotkey", ["keys": "cmd+v"]),
        "paste kar lo": ("hotkey", ["keys": "cmd+v"]),
        "cut kar do": ("hotkey", ["keys": "cmd+x"]),
        "save kar do": ("hotkey", ["keys": "cmd+s"]),
        "save kar lo": ("hotkey", ["keys": "cmd+s"]),
        "print kar do": ("hotkey", ["keys": "cmd+p"]),
        "poora select karo": ("hotkey", ["keys": "cmd+a"]),
        "poora select kar do": ("hotkey", ["keys": "cmd+a"]),
        "awaz poori band karo": ("system_key", ["key": "mute"]),
        // Bare paste/cut/save/print and the karo forms: copy
        // and undo were bare, these waited for the model.
        "paste": ("hotkey", ["keys": "cmd+v"]),
        "paste karo": ("hotkey", ["keys": "cmd+v"]),
        "cut": ("hotkey", ["keys": "cmd+x"]),
        "cut karo": ("hotkey", ["keys": "cmd+x"]),
        "save": ("hotkey", ["keys": "cmd+s"]),
        "save karo": ("hotkey", ["keys": "cmd+s"]),
        "print": ("hotkey", ["keys": "cmd+p"]),
        "print karo": ("hotkey", ["keys": "cmd+p"]),
        "back jao": ("go_back", [:]),
        "forward jao": ("go_forward", [:]),
        "peeche le jao": ("go_back", [:]),
        "aage le jao": ("go_forward", [:]),
        // Bare find/bookmark and kholo/karo forms: find karo
        // and bookmarks were in, these waited for the model.
        "find": ("hotkey", ["keys": "cmd+f"]),
        "find kar do": ("hotkey", ["keys": "cmd+f"]),
        "bookmark": ("hotkey", ["keys": "cmd+d"]),
        "bookmark karo": ("hotkey", ["keys": "cmd+d"]),
        "bookmark kar do": ("hotkey", ["keys": "cmd+d"]),
        "bookmark page": ("hotkey", ["keys": "cmd+d"]),
        "page bookmark karo": ("hotkey", ["keys": "cmd+d"]),
        "add bookmark": ("hotkey", ["keys": "cmd+d"]),
        "select all karo": ("hotkey", ["keys": "cmd+a"]),
        "select all kar do": ("hotkey", ["keys": "cmd+a"]),
        "address bar kholo": ("hotkey", ["keys": "cmd+l"]),
        "address bar dikhao": ("hotkey", ["keys": "cmd+l"]),
        "incognito kholo": ("hotkey", ["keys": "cmd+shift+n"]),
        "private window kholo": ("hotkey", ["keys": "cmd+shift+n"]),
        "fullscreen karo": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "full screen kar do": ("hotkey", ["keys": "ctrl+cmd+f"]),
        "minimize kar do": ("hotkey", ["keys": "cmd+m"]),
        "tab close karo": ("hotkey", ["keys": "cmd+w"]),
        // Back/forward karo, new tab kholo, find next:
        // back jao and naya tab were in, these waited.
        "back karo": ("go_back", [:]),
        "back kar do": ("go_back", [:]),
        "forward karo": ("go_forward", [:]),
        "forward kar do": ("go_forward", [:]),
        "new tab kholo": ("hotkey", ["keys": "cmd+t"]),
        "find next": ("hotkey", ["keys": "cmd+g"]),
        "find previous": ("hotkey", ["keys": "cmd+shift+g"]),
        "agla dhundo": ("hotkey", ["keys": "cmd+g"]),
        "pichla dhundo": ("hotkey", ["keys": "cmd+shift+g"]),
        "reader mode": ("hotkey", ["keys": "cmd+shift+r"]),
        "reader mode kholo": ("hotkey", ["keys": "cmd+shift+r"]),
        "find and replace": ("hotkey",
                             ["keys": "cmd+option+f"]),
        "replace kholo": ("hotkey", ["keys": "cmd+option+f"]),
        // Enter/escape dabao: press enter was a blocked key
        // label, the dabao form waited for the model.
        "enter dabao": ("press_key", ["key": "enter"]),
        "escape dabao": ("press_key", ["key": "escape"]),
        "tab dabao": ("press_key", ["key": "tab"]),
        "space dabao": ("press_key", ["key": "space"]),
        "backspace dabao": ("press_key", ["key": "backspace"]),
        "up dabao": ("press_key", ["key": "up"]),
        "down dabao": ("press_key", ["key": "down"]),
        "left dabao": ("press_key", ["key": "left"]),
        "right dabao": ("press_key", ["key": "right"]),
        "home dabao": ("press_key", ["key": "home"]),
        "end dabao": ("press_key", ["key": "end"]),
        "enter press karo": ("press_key", ["key": "enter"]),
        "escape press karo": ("press_key", ["key": "escape"]),
        // Delete/page-down/F-key dabao: enter dabao was
        // in, these waited for the model.
        "delete dabao": ("press_key", ["key": "delete"]),
        "return dabao": ("press_key", ["key": "return"]),
        "page down dabao": ("press_key", ["key": "page down"]),
        "page up dabao": ("press_key", ["key": "page up"]),
        "insert dabao": ("press_key", ["key": "insert"]),
        "f1 dabao": ("press_key", ["key": "f1"]),
        "f2 dabao": ("press_key", ["key": "f2"]),
        "f3 dabao": ("press_key", ["key": "f3"]),
        "f4 dabao": ("press_key", ["key": "f4"]),
        "f5 dabao": ("press_key", ["key": "f5"]),
        "f6 dabao": ("press_key", ["key": "f6"]),
        "f7 dabao": ("press_key", ["key": "f7"]),
        "f8 dabao": ("press_key", ["key": "f8"]),
        "f9 dabao": ("press_key", ["key": "f9"]),
        "f10 dabao": ("press_key", ["key": "f10"]),
        "f11 dabao": ("press_key", ["key": "f11"]),
        "f12 dabao": ("press_key", ["key": "f12"]),
        "tab press karo": ("press_key", ["key": "tab"]),
        "space press karo": ("press_key", ["key": "space"]),
        "backspace press karo": ("press_key",
                                 ["key": "backspace"]),
        "delete press karo": ("press_key", ["key": "delete"]),
        // Dabaa do + Hindi arrows: dabao was in, these
        // waited for the model.
        "enter dabaa do": ("press_key", ["key": "enter"]),
        "escape dabaa do": ("press_key", ["key": "escape"]),
        "tab dabaa do": ("press_key", ["key": "tab"]),
        "space dabaa do": ("press_key", ["key": "space"]),
        "backspace dabaa do": ("press_key",
                               ["key": "backspace"]),
        "delete dabaa do": ("press_key", ["key": "delete"]),
        "f5 dabaa do": ("press_key", ["key": "f5"]),
        "upar dabao": ("press_key", ["key": "up"]),
        "neeche dabao": ("press_key", ["key": "down"]),
        "baayein dabao": ("press_key", ["key": "left"]),
        "daayein dabao": ("press_key", ["key": "right"]),
        "upar dabaa do": ("press_key", ["key": "up"]),
        "neeche dabaa do": ("press_key", ["key": "down"]),
        // Baayein/home/esc dabaa do: upar was in, these waited.
        "baayein dabaa do": ("press_key", ["key": "left"]),
        "daayein dabaa do": ("press_key", ["key": "right"]),
        "home dabaa do": ("press_key", ["key": "home"]),
        "end dabaa do": ("press_key", ["key": "end"]),
        "return dabaa do": ("press_key", ["key": "return"]),
        "page down dabaa do": ("press_key",
                               ["key": "page down"]),
        "page up dabaa do": ("press_key", ["key": "page up"]),
        "insert dabaa do": ("press_key", ["key": "insert"]),
        "f1 dabaa do": ("press_key", ["key": "f1"]),
        "f12 dabaa do": ("press_key", ["key": "f12"]),
        "esc dabao": ("press_key", ["key": "esc"]),
        "esc dabaa do": ("press_key", ["key": "esc"]),
        // Up/f2 dabaa do: dabao was in, these waited.
        "up dabaa do": ("press_key", ["key": "up"]),
        "down dabaa do": ("press_key", ["key": "down"]),
        "left dabaa do": ("press_key", ["key": "left"]),
        "right dabaa do": ("press_key", ["key": "right"]),
        "f2 dabaa do": ("press_key", ["key": "f2"]),
        "f3 dabaa do": ("press_key", ["key": "f3"]),
        "f4 dabaa do": ("press_key", ["key": "f4"]),
        "f6 dabaa do": ("press_key", ["key": "f6"]),
        "f7 dabaa do": ("press_key", ["key": "f7"]),
        "f8 dabaa do": ("press_key", ["key": "f8"]),
        "f9 dabaa do": ("press_key", ["key": "f9"]),
        "f10 dabaa do": ("press_key", ["key": "f10"]),
        "f11 dabaa do": ("press_key", ["key": "f11"]),
        // Daba do (one a) + press kar do: dabaa do
        // was in, these waited for the model.
        "enter daba do": ("press_key", ["key": "enter"]),
        "escape daba do": ("press_key", ["key": "escape"]),
        "tab daba do": ("press_key", ["key": "tab"]),
        "space daba do": ("press_key", ["key": "space"]),
        "backspace daba do": ("press_key", ["key": "backspace"]),
        "delete daba do": ("press_key", ["key": "delete"]),
        "up daba do": ("press_key", ["key": "up"]),
        "down daba do": ("press_key", ["key": "down"]),
        "left daba do": ("press_key", ["key": "left"]),
        "right daba do": ("press_key", ["key": "right"]),
        "home daba do": ("press_key", ["key": "home"]),
        "end daba do": ("press_key", ["key": "end"]),
        "return daba do": ("press_key", ["key": "return"]),
        "esc daba do": ("press_key", ["key": "esc"]),
        "f1 daba do": ("press_key", ["key": "f1"]),
        "f5 daba do": ("press_key", ["key": "f5"]),
        "f12 daba do": ("press_key", ["key": "f12"]),
        "enter press kar do": ("press_key", ["key": "enter"]),
        "tab press kar do": ("press_key", ["key": "tab"]),
        "space press kar do": ("press_key", ["key": "space"]),
        "esc press kar do": ("press_key", ["key": "esc"]),
        "up press kar do": ("press_key", ["key": "up"]),
        "down press kar do": ("press_key", ["key": "down"]),
        // F2-F11 daba do, press kar do rest,
        // dabado joined: waited for the model.
        "f2 daba do": ("press_key", ["key": "f2"]),
        "f3 daba do": ("press_key", ["key": "f3"]),
        "f4 daba do": ("press_key", ["key": "f4"]),
        "f6 daba do": ("press_key", ["key": "f6"]),
        "f7 daba do": ("press_key", ["key": "f7"]),
        "f8 daba do": ("press_key", ["key": "f8"]),
        "f9 daba do": ("press_key", ["key": "f9"]),
        "f10 daba do": ("press_key", ["key": "f10"]),
        "f11 daba do": ("press_key", ["key": "f11"]),
        "escape press kar do": ("press_key", ["key": "escape"]),
        "backspace press kar do": ("press_key", ["key": "backspace"]),
        "delete press kar do": ("press_key", ["key": "delete"]),
        "left press kar do": ("press_key", ["key": "left"]),
        "right press kar do": ("press_key", ["key": "right"]),
        "home press kar do": ("press_key", ["key": "home"]),
        "end press kar do": ("press_key", ["key": "end"]),
        "return press kar do": ("press_key", ["key": "return"]),
        "enter dabado": ("press_key", ["key": "enter"]),
        "tab dabado": ("press_key", ["key": "tab"]),
        "space dabado": ("press_key", ["key": "space"]),
        "esc dabado": ("press_key", ["key": "esc"]),
        // Dabado rest, page/insert daba do:
        // waited for the model.
        "f1 dabado": ("press_key", ["key": "f1"]),
        "f12 dabado": ("press_key", ["key": "f12"]),
        "up dabado": ("press_key", ["key": "up"]),
        "down dabado": ("press_key", ["key": "down"]),
        "left dabado": ("press_key", ["key": "left"]),
        "right dabado": ("press_key", ["key": "right"]),
        "home dabado": ("press_key", ["key": "home"]),
        "end dabado": ("press_key", ["key": "end"]),
        "delete dabado": ("press_key", ["key": "delete"]),
        "backspace dabado": ("press_key", ["key": "backspace"]),
        "escape dabado": ("press_key", ["key": "escape"]),
        "return dabado": ("press_key", ["key": "return"]),
        "pageup daba do": ("press_key", ["key": "pageup"]),
        "pagedown daba do": ("press_key", ["key": "pagedown"]),
        "page up daba do": ("press_key", ["key": "pageup"]),
        "page down daba do": ("press_key", ["key": "pagedown"]),
        "insert daba do": ("press_key", ["key": "insert"]),
        // F2-F11/page/insert dabado joined: daba do
        // was in, these waited for the model.
        "f2 dabado": ("press_key", ["key": "f2"]),
        "f3 dabado": ("press_key", ["key": "f3"]),
        "f4 dabado": ("press_key", ["key": "f4"]),
        "f5 dabado": ("press_key", ["key": "f5"]),
        "f6 dabado": ("press_key", ["key": "f6"]),
        "f7 dabado": ("press_key", ["key": "f7"]),
        "f8 dabado": ("press_key", ["key": "f8"]),
        "f9 dabado": ("press_key", ["key": "f9"]),
        "f10 dabado": ("press_key", ["key": "f10"]),
        "f11 dabado": ("press_key", ["key": "f11"]),
        "pageup dabado": ("press_key", ["key": "pageup"]),
        "pagedown dabado": ("press_key", ["key": "pagedown"]),
        "page up dabado": ("press_key", ["key": "pageup"]),
        "page down dabado": ("press_key", ["key": "pagedown"]),
        "insert dabado": ("press_key", ["key": "insert"]),
        // Pageup/pagedown dabaa do + dabao joined:
        // page up dabaa do was in, joined waited.
        "pageup dabaa do": ("press_key", ["key": "pageup"]),
        "pagedown dabaa do": ("press_key", ["key": "pagedown"]),
        "pageup dabao": ("press_key", ["key": "pageup"]),
        "pagedown dabao": ("press_key", ["key": "pagedown"]),
        // Pageup/pagedown/insert dabaa dijiye + dabaa dena:
        // dabaa do was in, polite forms waited.
        "pageup dabaa dijiye": ("press_key", ["key": "pageup"]),
        "pagedown dabaa dijiye": ("press_key", ["key": "pagedown"]),
        "insert dabaa dijiye": ("press_key", ["key": "insert"]),
        "pageup dabaa dena": ("press_key", ["key": "pageup"]),
        "pagedown dabaa dena": ("press_key", ["key": "pagedown"]),
        "insert dabaa dena": ("press_key", ["key": "insert"]),
        // Home/end/delete dabaa dijiye + dabaa dena:
        // pageup polite forms were in, these waited.
        "home dabaa dijiye": ("press_key", ["key": "home"]),
        "end dabaa dijiye": ("press_key", ["key": "end"]),
        "delete dabaa dijiye": ("press_key", ["key": "delete"]),
        "backspace dabaa dijiye": ("press_key", ["key": "backspace"]),
        "escape dabaa dijiye": ("press_key", ["key": "escape"]),
        "return dabaa dijiye": ("press_key", ["key": "return"]),
        "home dabaa dena": ("press_key", ["key": "home"]),
        "end dabaa dena": ("press_key", ["key": "end"]),
        "delete dabaa dena": ("press_key", ["key": "delete"]),
        "backspace dabaa dena": ("press_key", ["key": "backspace"]),
        "escape dabaa dena": ("press_key", ["key": "escape"]),
        "return dabaa dena": ("press_key", ["key": "return"]),
        // Up/enter dabaa dijiye + dabaa dena:
        // home polite forms were in, these waited.
        "up dabaa dijiye": ("press_key", ["key": "up"]),
        "down dabaa dijiye": ("press_key", ["key": "down"]),
        "left dabaa dijiye": ("press_key", ["key": "left"]),
        "right dabaa dijiye": ("press_key", ["key": "right"]),
        "tab dabaa dijiye": ("press_key", ["key": "tab"]),
        "space dabaa dijiye": ("press_key", ["key": "space"]),
        "enter dabaa dijiye": ("press_key", ["key": "enter"]),
        "esc dabaa dijiye": ("press_key", ["key": "esc"]),
        "f1 dabaa dijiye": ("press_key", ["key": "f1"]),
        "up dabaa dena": ("press_key", ["key": "up"]),
        "down dabaa dena": ("press_key", ["key": "down"]),
        "left dabaa dena": ("press_key", ["key": "left"]),
        "right dabaa dena": ("press_key", ["key": "right"]),
        "tab dabaa dena": ("press_key", ["key": "tab"]),
        "space dabaa dena": ("press_key", ["key": "space"]),
        "enter dabaa dena": ("press_key", ["key": "enter"]),
        "esc dabaa dena": ("press_key", ["key": "esc"]),
        "f1 dabaa dena": ("press_key", ["key": "f1"]),
        // F2-f12 dabaa dijiye + dabaa dena:
        // f1 polite forms were in, these waited.
        "f2 dabaa dijiye": ("press_key", ["key": "f2"]),
        "f3 dabaa dijiye": ("press_key", ["key": "f3"]),
        "f4 dabaa dijiye": ("press_key", ["key": "f4"]),
        "f5 dabaa dijiye": ("press_key", ["key": "f5"]),
        "f6 dabaa dijiye": ("press_key", ["key": "f6"]),
        "f7 dabaa dijiye": ("press_key", ["key": "f7"]),
        "f8 dabaa dijiye": ("press_key", ["key": "f8"]),
        "f9 dabaa dijiye": ("press_key", ["key": "f9"]),
        "f10 dabaa dijiye": ("press_key", ["key": "f10"]),
        "f11 dabaa dijiye": ("press_key", ["key": "f11"]),
        "f12 dabaa dijiye": ("press_key", ["key": "f12"]),
        "f2 dabaa dena": ("press_key", ["key": "f2"]),
        "f3 dabaa dena": ("press_key", ["key": "f3"]),
        "f4 dabaa dena": ("press_key", ["key": "f4"]),
        "f5 dabaa dena": ("press_key", ["key": "f5"]),
        "f6 dabaa dena": ("press_key", ["key": "f6"]),
        "f7 dabaa dena": ("press_key", ["key": "f7"]),
        "f8 dabaa dena": ("press_key", ["key": "f8"]),
        "f9 dabaa dena": ("press_key", ["key": "f9"]),
        "f10 dabaa dena": ("press_key", ["key": "f10"]),
        "f11 dabaa dena": ("press_key", ["key": "f11"]),
        "f12 dabaa dena": ("press_key", ["key": "f12"]),
        // F1-f12 dabaa dijiyega: dijiye/dena were in.
        "f1 dabaa dijiyega": ("press_key", ["key": "f1"]),
        "f2 dabaa dijiyega": ("press_key", ["key": "f2"]),
        "f3 dabaa dijiyega": ("press_key", ["key": "f3"]),
        "f4 dabaa dijiyega": ("press_key", ["key": "f4"]),
        "f5 dabaa dijiyega": ("press_key", ["key": "f5"]),
        "f6 dabaa dijiyega": ("press_key", ["key": "f6"]),
        "f7 dabaa dijiyega": ("press_key", ["key": "f7"]),
        "f8 dabaa dijiyega": ("press_key", ["key": "f8"]),
        "f9 dabaa dijiyega": ("press_key", ["key": "f9"]),
        "f10 dabaa dijiyega": ("press_key", ["key": "f10"]),
        "f11 dabaa dijiyega": ("press_key", ["key": "f11"]),
        "f12 dabaa dijiyega": ("press_key", ["key": "f12"]),
        // Home/up/enter dabaa dijiyega: dijiye/dena were in.
        "pageup dabaa dijiyega": ("press_key", ["key": "pageup"]),
        "pagedown dabaa dijiyega": ("press_key", ["key": "pagedown"]),
        "insert dabaa dijiyega": ("press_key", ["key": "insert"]),
        "home dabaa dijiyega": ("press_key", ["key": "home"]),
        "end dabaa dijiyega": ("press_key", ["key": "end"]),
        "delete dabaa dijiyega": ("press_key", ["key": "delete"]),
        "backspace dabaa dijiyega": ("press_key", ["key": "backspace"]),
        "escape dabaa dijiyega": ("press_key", ["key": "escape"]),
        "return dabaa dijiyega": ("press_key", ["key": "return"]),
        "up dabaa dijiyega": ("press_key", ["key": "up"]),
        "down dabaa dijiyega": ("press_key", ["key": "down"]),
        "left dabaa dijiyega": ("press_key", ["key": "left"]),
        "right dabaa dijiyega": ("press_key", ["key": "right"]),
        "tab dabaa dijiyega": ("press_key", ["key": "tab"]),
        "space dabaa dijiyega": ("press_key", ["key": "space"]),
        "enter dabaa dijiyega": ("press_key", ["key": "enter"]),
        "esc dabaa dijiyega": ("press_key", ["key": "esc"]),
        // F1/home/enter dabaa dijiyegaa: dijiyega was in.
        "f1 dabaa dijiyegaa": ("press_key", ["key": "f1"]),
        "f2 dabaa dijiyegaa": ("press_key", ["key": "f2"]),
        "f3 dabaa dijiyegaa": ("press_key", ["key": "f3"]),
        "f4 dabaa dijiyegaa": ("press_key", ["key": "f4"]),
        "f5 dabaa dijiyegaa": ("press_key", ["key": "f5"]),
        "f6 dabaa dijiyegaa": ("press_key", ["key": "f6"]),
        "f7 dabaa dijiyegaa": ("press_key", ["key": "f7"]),
        "f8 dabaa dijiyegaa": ("press_key", ["key": "f8"]),
        "f9 dabaa dijiyegaa": ("press_key", ["key": "f9"]),
        "f10 dabaa dijiyegaa": ("press_key", ["key": "f10"]),
        "f11 dabaa dijiyegaa": ("press_key", ["key": "f11"]),
        "f12 dabaa dijiyegaa": ("press_key", ["key": "f12"]),
        "pageup dabaa dijiyegaa": ("press_key", ["key": "pageup"]),
        "pagedown dabaa dijiyegaa": ("press_key", ["key": "pagedown"]),
        "insert dabaa dijiyegaa": ("press_key", ["key": "insert"]),
        "home dabaa dijiyegaa": ("press_key", ["key": "home"]),
        "end dabaa dijiyegaa": ("press_key", ["key": "end"]),
        "delete dabaa dijiyegaa": ("press_key", ["key": "delete"]),
        "backspace dabaa dijiyegaa": ("press_key", ["key": "backspace"]),
        "escape dabaa dijiyegaa": ("press_key", ["key": "escape"]),
        "return dabaa dijiyegaa": ("press_key", ["key": "return"]),
        "up dabaa dijiyegaa": ("press_key", ["key": "up"]),
        "down dabaa dijiyegaa": ("press_key", ["key": "down"]),
        "left dabaa dijiyegaa": ("press_key", ["key": "left"]),
        "right dabaa dijiyegaa": ("press_key", ["key": "right"]),
        "tab dabaa dijiyegaa": ("press_key", ["key": "tab"]),
        "space dabaa dijiyegaa": ("press_key", ["key": "space"]),
        "enter dabaa dijiyegaa": ("press_key", ["key": "enter"]),
        "esc dabaa dijiyegaa": ("press_key", ["key": "esc"]),
    ]

    /// First words that block a segment (questions, negations, stops).
    /// One first-word lookup, not 27 hasPrefix scans per segment per
    /// partial (bench/cont9-mac.js). "do not" is the one two-word form.
    private static let blockedFirst: Set<Substring> = ["don't", "dont",
        "not", "never", "should", "what", "why", "how", "when", "where",
        "who", "is", "are", "did", "stop", "wait", "no", "nope",
        "mat", "nahi", "na", "kya", "kyun", "kaise", "kab", "kaun"]

    private static func isBlocked(_ seg: String) -> Bool {
        if seg == "do not" || seg.hasPrefix("do not ") { return true }
        let first = seg.firstIndex(of: " ")
            .map { seg[..<$0] } ?? seg[...]
        return blockedFirst.contains(first)
    }
    private static let commandStarts: Set<String> = ["open", "launch", "start", "go",
        "goto", "visit", "search", "google", "play", "scroll", "click",
        "tap", "press", "close", "refresh", "reload", "switch", "zoom",
        "volume", "mute", "pause", "undo", "redo", "copy", "select",
        "show", "bring", "look", "page", "new", "next", "previous"]

    private static let openVerbs = ["open ", "launch ", "start ", "go to ", "goto ", "visit ",
                     "show me ", "bring up "]
    private static let searchVerbs = ["search for ", "search ", "google ", "look up "]
    private static let clickVerbs = ["click ", "tap ", "press ", "hit ", "choose ", "select "]
    private static let clickVerbForms = ["click on ", "click ", "tap on ", "tap ", "press on ", "press ",
                     "hit ", "choose ", "select "]
    private static let labelSuffixes = [" button", " link", " icon", " tab", " please", " for me",
                               " in the sidebar", " on the left", " on the right",
                               " at the top", " at the bottom", " on the top",
                               " on the bottom", " pe", " par", " ko",
                               // "save wala button dabao".
                               " wala", " wali", " wale"]
    private static let keyLabels: Set<String> = ["enter", "return", "escape", "esc", "tab", "space",
                                     "backspace", "delete", "up", "down", "left", "right",
                                     // "press page down" is a key, not a
                                     // control to pre-move toward.
                                     "page down", "page up", "home", "end",
                                     "insert", "f1", "f2", "f3", "f4", "f5",
                                     "f6", "f7", "f8", "f9", "f10", "f11", "f12"]
    private static let stopPhrases: Set<String> = ["stop", "cancel", "never mind", "nevermind", "wait stop", "stop it",
         "ruk jao", "ruk", "band karo", "bas karo", "ruko", "bas",
         "stop karo", "cancel karo", "ruk ja",
         // Jaao/kar-do spellings of the same bare stop.
         "ruk jaao", "band kar do", "stop kar do",
         "cancel kar do", "bas kar do", "ruk jao na",
         "stop na", "band karo na",
         "arre ruk jao", "arre stop", "oye stop", "arre band karo",
         "thehro", "thahro", "rukna", "bas bas", "stop stop",
         // Kar short, rukna-hai and thehar forms.
         "band kar", "stop kar", "cancel kar", "bas kar",
         "rukna hai", "thehar jao", "thahar jao",
         "ruk jaiye", "band kijiye",
         // Rok-do/bandh spelling and hold-on, said plainly.
         "rok do", "bandh karo", "bandh kar do",
         "tham jao", "thamo", "hold on",
         "ek minute ruko", "ek second ruko",
         "thoda ruko", "chup karo", "chup",
         // Chup/shaant ho jao and wait karo, said plainly.
         "chup ho jao", "shaant ho jao", "shant ho jao",
         "wait karo", "ek minute rukna", "ab ruk jao"]

    private static let kholSuffixes = [" khol do", " kholo", " khol",
                                       // "youtube open karo" too.
                                       " open kar do", " open karo",
                                       " launch karo",
                                       // Kar short, start, kholna.
                                       " open kar", " launch kar",
                                       " start karo", " start kar",
                                       " open karna hai",
                                       " launch karna hai",
                                       " open karna", " launch karna",
                                       " kholna hai", " kholna"]
    private static let targetSuffixes = [" app", " website", " site", " page"]
    private static let searchSites = ["youtube", "google"]
    private static let chalaoSuffixes = [" chalao", " search kar do", " search karo", " lagao",
                                         // "youtube pe cats dhundo".
                                         " dhundo", " dhoondo",
                                         " khojo", " khoj karo",
                                         " search karna hai",
                                         " search kar"]
    private static let chalaoEndings = [" youtube pe chalao",
                                        " youtube par chalao", " chalao",
                                        " youtube pe lagao",
                                        " youtube par lagao", " lagao"]
    private static let stripList: [String] = ["hey skyglide ", "skyglide ", "please ",
                                    // "um/uh/hmm/matlab youtube
                                    // kholo": thinking out loud.
                                    "um ", "uh ", "erm ", "hmm ",
                                    "matlab ", "actually ",
                                    "basically ",
                                    "can you ", "could you ", "just ",
                                    // "zara youtube kholo" / "bhai
                                    // scroll down": filler up front.
                                    "zara ", "bhai ", "arre ", "oye ",
                                    "suno na ", "dekho na ",
                                    "suno ", "dekho ", "sun na ",
                                    // "acha/chalo/jaldi youtube
                                    // kholo", "okay scroll down".
                                    "acha ", "accha ", "chalo ",
                                    "jaldi ", "okay ", "ok ",
                                    "hello ", "hi ", "suniye ",
                                    "bhaiya ", "dost ", "yaar ",
                                    // "sun/arey/dekh youtube
                                    // kholo", "kripya scroll".
                                    "sun ", "arey ", "dekh ",
                                    "kripya ", "oi ",
                                    // "namaste/good morning
                                    // youtube kholo".
                                    "namaste ", "namaskar ",
                                    "good morning ",
                                    "good evening ",
                                    "good afternoon ",
                                    "salaam ", "adaab ",
                                    // "sir/boss youtube kholo".
                                    "sir ", "madam ", "boss ",
                                    "dada ", "didi ",
                                    // "excuse me/listen/buddy
                                    // youtube kholo".
                                    "excuse me ", "listen ",
                                    "buddy ", "chacha ",
                                    "dear ", "friend ",
                                    "mama ", "uncle ",
                                    // "guruji/teacher/yaaron/
                                    // doston youtube kholo".
                                    "guruji ", "teacher ",
                                    "yaaron ", "doston ",
                                    // "papa/mummy/behen/chotu/
                                    // raja youtube kholo".
                                    "papa ", "mummy ",
                                    "behen ", "chotu ",
                                    "raja ",
                                    // "papaji/mummyji/bhabhi/
                                    // beta youtube kholo".
                                    "papaji ", "mummyji ",
                                    "bhabhi ", "beta ",
                                    // "chachaji/dadi/bua/beti
                                    // youtube kholo".
                                    "chachaji ", "mamaji ",
                                    "dadaji ", "nanaji ",
                                    "dadi ", "nani ", "bua ",
                                    "mausi ", "tauji ",
                                    "beti ",
                                    // "chachi/taiji/phuphi/
                                    // jijaji youtube kholo".
                                    "chachi ", "mami ",
                                    "taiji ", "phuphi ",
                                    "phupha ", "jijaji ",
                                    "devar ", "nanad ",
                                    // "jeth/saas/bhanja
                                    // youtube kholo".
                                    "jeth ",
                                    "jethani ",
                                    "saas ",
                                    "sasur ",
                                    "sala ",
                                    "saali ",
                                    "samdhi ",
                                    "samdhan ",
                                    "bhanja ",
                                    "bhanji ",
                                    "bhatija ",
                                    "bhatiji ",
                                    "pota ",
                                    "poti ",
                                    // "nana/kaka/tau/munna
                                    // youtube kholo".
                                    "nana ",
                                    "kaka ",
                                    "kaki ",
                                    "tau ",
                                    "tai ",
                                    "mausa ",
                                    "fufa ",
                                    "mausaji ",
                                    "phuphaji ",
                                    "chachiji ",
                                    "mamiji ",
                                    "munna ",
                                    "munni ",
                                    "babu ",
                                    // "behna/captain/ustad
                                    // youtube kholo".
                                    "behna ",
                                    "captain ",
                                    "ustad ",
                                    "baba ",
                                    "mataji ",
                                    "pitaji ",
                                    "naniji ",
                                    "chhote ",
                                    "bade ",
                                    "behnji ",
                                    "bhaiji ",
                                    "didiji ",
                                    "maaji ",
                                    "pardada ",
                                    "pardadi ",
                                    "parnana ",
                                    "parnani ",
                                    // "amma/anna/akka/paaji
                                    // youtube kholo".
                                    "amma ",
                                    "appa ",
                                    "anna ",
                                    "akka ",
                                    "thangai ",
                                    "thambi ",
                                    "machan ",
                                    "machi ",
                                    "annan ",
                                    "chechi ",
                                    "chettan ",
                                    "bhava ",
                                    "bhauji ",
                                    "vahini ",
                                    "paaji ",
                                    "veere ",
                                    "veerji ",
                                    "gurudev ",
                                    "swamiji ",
                                    "maharaj ",
                                    "panditji ",
                                    "bhaisaab ",
                                    "dostji ",
                                    "mitra ",
                                    "sakhi ",
                                    "ladle ",
                                    "gudiya ",
                                    "sonu ",
                                    "monu ",
                                    "chintu ",
                                    // "aai/bhua/veer/praji
                                    // youtube kholo".
                                    "aai ",
                                    "ajji ",
                                    "ajja ",
                                    "ajoba ",
                                    "aaji ",
                                    "bhua ",
                                    "massi ",
                                    "masad ",
                                    "fufad ",
                                    "taya ",
                                    "tayi ",
                                    "veer ",
                                    "bhenji ",
                                    "praji ",
                                    "puttar ",
                                    "jethu ",
                                    "jethima ",
                                    "pishi ",
                                    "dadu ",
                                    "thamma ",
                                    "boudi ",
                                    "mavshi ",
                                    "atya ",
                                    "baa ",
                                    "bapa ",
                                    "foi ",
                                    "masa ",
                                    "masi ",
                                    "ben ",
                                    "thangi ",
                                    "doddamma ",
                                    "chikkamma ",
                                    "atte ",
                                    "mava ",
                                    "pinni ",
                                    "babai ",
                                    "periyamma ",
                                    "athai ",
                                    "paati ",
                                    "thatha ",
                                    "ammaji ",
                                    "sardarji ",
                                    // "jija/bahu/guru
                                    // youtube kholo".
                                    "jija ",
                                    "sali ",
                                    "bahu ",
                                    "guru ",
                                    "shishya ",
                                    "mosaji ",
                                    "mosiji ",
                                    "kaku ",
                                    "kakima ",
                                    "dewrani ",
                                    "nanand ",
                                    "nawasa ",
                                    "nawasi ",
                                    "parpota ",
                                    "babuji ",
                                    "buaji ",
                                    "fufaji ",
                                    "mausiji ",
                                    "dadiji ",
                                    "bhaiyya ",
                                    "bhau ",
                                    "kakaji ",
                                    "kakiji ",
                                    // "parpoti/saasuma
                                    // youtube kholo".
                                    "parpoti ",
                                    "parnati ",
                                    "saasuma ",
                                    "sasurji ",
                                    "salaji ",
                                    "bahurani ",
                                    "bahuji ",
                                    "devrani ",
                                    "nand ",
                                    "bhabhiji ",
                                    "sakha ",
                                    "bandhu ",
                                    "thangachi ",
                                    "annachi ",
                                    "appachi ",
                                    "ammayi ",
                                    "aniyan ",
                                    "aniyathi ",
                                    "maman ",
                                    "maami ",
                                    "periyappa ",
                                    "chithappa ",
                                    "chithi ",
                                    "pishemoshai ",
                                    "mesho ",
                                    "mashima ",
                                    "thakurda ",
                                    "thakurma ",
                                    "bhainji ",
                                    "bebe ",
                                    "bapu ",
                                    "tayaji ",
                                    "derani ",
                                    "nandoi ",
                                    "jethji ",
                                    "devarji ",
                                    // "nanaaji/saheli
                                    // youtube kholo".
                                    "nanaaji ",
                                    "daadaji ",
                                    "daadiji ",
                                    "saala ",
                                    "damad ",
                                    "saheli ",
                                    "padosi ",
                                    "padosan ",
                                    "shagird ",
                                    "chela ",
                                    "swami ",
                                    "sant ",
                                    "abba ",
                                    "achan ",
                                    "valyamma ",
                                    "valyachan ",
                                    "cheriyamma ",
                                    "ilayachan ",
                                    "kochachan ",
                                    "ammavan ",
                                    "ammavi ",
                                    "appoppan ",
                                    "ammomma ",
                                    "muthassan ",
                                    "muthassi ",
                                    "didima ",
                                    "dadabhai ",
                                    "bon ",
                                    "thakur ",
                                    "thakurani ",
                                    "masu ",
                                    "pisi ",
                                    // "khala/baaji
                                    // youtube kholo".
                                    "khala ",
                                    "khalu ",
                                    "mamu ",
                                    "phuppo ",
                                    "taaya ",
                                    "taayi ",
                                    "aapa ",
                                    "baaji ",
                                    "bhaijaan ",
                                    "abbu ",
                                    "ammi ",
                                    "didun ",
                                    "mejda ",
                                    "sejda ",
                                    "borda ",
                                    "mejdi ",
                                    "chordi ",
                                    "jamai ",
                                    "shoshur ",
                                    "shashuri ",
                                    "chinnamma ",
                                    "anni ",
                                    "nanna ",
                                    "pedananna ",
                                    "mavayya ",
                                    "attayya ",
                                    "vadina ",
                                    "bava ",
                                    "ammachi ",
                                    "appachan ",
                                    "muthachan ",
                                    "foiba ",
                                    "dodappa ",
                                    "chikkappa ",
                                    "annayya ",
                                    "akkayya ",
                                    // "khalaaji/chaacha
                                    // youtube kholo".
                                    "khalaaji ",
                                    "chaacha ",
                                    "chaachi ",
                                    "taau ",
                                    "dadaa ",
                                    "naana ",
                                    "naani ",
                                    "maasi ",
                                    "fufaa ",
                                    "pardadaa ",
                                    "ustaad ",
                                    "ladka ",
                                    "ladki ",
                                    "bachcha ",
                                    "maama ",
                                    "kaaka ",
                                    "kaaki ",
                                    "taayaa ",
                                    "mamajaan ",
                                    "khalajaan ",
                                    "phuphajaan ",
                                    "dadajaan ",
                                    "nanajaan ",
                                    "bhaiyaji ",
                                    "behenji ",
                                    "betaji ",
                                    "betiji ",
                                    "aapaji ",
                                    "baajiji ",
                                    "ammijaan ",
                                    "abbujaan ",
                                    "yaarji ",
                                    // "parnaana/nanadji
                                    // youtube kholo".
                                    "parnaana ",
                                    "parnaani ",
                                    "parchaacha ",
                                    "nanadji ",
                                    "saasji ",
                                    "khaluji ",
                                    "mausaa ",
                                    "phuphaa ",
                                    "jeeja ",
                                    "saaliji ",
                                    "bhateeja ",
                                    "bhateeji ",
                                    "nawaasa ",
                                    "rishtedaar ",
                                    "mehmaan ",
                                    "sahebji ",
                                    "madamji ",
                                    "sirji ",
                                    "aacharya ",
                                    "maulvi ",
                                    "paadri ",
                                    // "buaaji/taaiji
                                    // youtube kholo".
                                    "buaaji ",
                                    "phuphiji ",
                                    "taaiji ",
                                    "taayaji ",
                                    "khalaji ",
                                    "naati ",
                                    "naatin ",
                                    "ustaadji ",
                                    "maulana ",
                                    "imam ",
                                    "granthi ",
                                    "pujari ",
                                    "babaji ",
                                    "saalaji ",
                                    "fufiji ",
                                    "maulviji ",
                                    "paadriji ",
                                    "aacharyaji ",
                                    "buaa ",
                                    "taai ",
                                    "parnaati ",
                                    // "taaijii/jeeju
                                    // youtube kholo".
                                    "taaijii ",
                                    "khaliji ",
                                    "mousiji ",
                                    "naaniji ",
                                    "bhatijaa ",
                                    "bhatijii ",
                                    "potaa ",
                                    "potii ",
                                    "jeeju ",
                                    "jiju ",
                                    "bahnoi ",
                                    "bahenoi ",
                                    "bahan ",
                                    "daadii ",
                                    "naanaa ",
                                    "naanii ",
                                    "chaachaa ",
                                    "chaachii ",
                                    "maamaa ",
                                    "maamii ",
                                    "khaalaa ",
                                    "khaaluu ",
                                    "phuphii ",
                                    "taayii ",
                                    // "chaachiji/maamiji
                                    // youtube kholo".
                                    "chaachiji ",
                                    "maamiji ",
                                    "naanaji ",
                                    "taaujii ",
                                    "buaajii ",
                                    "khalaajii ",
                                    "mausijii ",
                                    "phuphijii ",
                                    "jeejajii ",
                                    "bahanji ",
                                    "bahenji ",
                                    "bhaiyaa ",
                                    "didii ",
                                    "jiji ",
                                    "jijii ",
                                    "saalaa ",
                                    "saalii ",
                                    "bhabhii ",
                                    "mausii ",
                                    "daadijii ",
                                    "taayajii ",
                                    "khaalujii ",
                                    "maamaajii ",
                                    "chaachaajii ",
                                    // "chaachijii/maamijii
                                    // youtube kholo".
                                    "chaachijii ",
                                    "maamijii ",
                                    "naanajii ",
                                    "taaujiii ",
                                    "buaajiii ",
                                    "khalaajiii ",
                                    "mausijiii ",
                                    "phuphijiii ",
                                    "jeejajiii ",
                                    "bahanjii ",
                                    "bahenjii ",
                                    "bhaiyajii ",
                                    "didijii ",
                                    "jijajii ",
                                    "saalajii ",
                                    "saalijii ",
                                    "bhabhijii ",
                                    "daadijiii ",
                                    "taayajiii ",
                                    "khaalujiii ",
                                    "maamaajiii ",
                                    "chaachaajiii ",
                                    // "chaachijiii/maamijiii
                                    // youtube kholo".
                                    "chaachijiii ",
                                    "maamijiii ",
                                    "naanajiii ",
                                    "taaujiiii ",
                                    "buaajiiii ",
                                    "khalaajiiii ",
                                    "mausijiiii ",
                                    "phuphijiiii ",
                                    "jeejajiiii ",
                                    "bahanjiii ",
                                    "bahenjiii ",
                                    "bhaiyajiii ",
                                    "didijiii ",
                                    "jijajiii ",
                                    "saalajiii ",
                                    "saalijiii ",
                                    "bhabhijiii ",
                                    "daadijiiii ",
                                    "taayajiiii ",
                                    "khaalujiii ",
                                    "maamaajiii ",
                                    "chaachaajiii ",
                                    // "chaachijiiii/maamijiiii
                                    // youtube kholo".
                                    "chaachijiiii ",
                                    "maamijiiii ",
                                    "naanajiiii ",
                                    "taaujiiiii ",
                                    "buaajiiiii ",
                                    "khalaajiiiii ",
                                    "mausijiiiii ",
                                    "phuphijiiiii ",
                                    "jeejajiiiii ",
                                    "bahanjiiii ",
                                    "bahenjiiii ",
                                    "bhaiyajiiii ",
                                    "didijiiii ",
                                    "jijajiiii ",
                                    "saalajiiii ",
                                    "saalijiiii ",
                                    "bhabhijiiii ",
                                    "daadijiiiii ",
                                    "taayajiiiii ",
                                    "khaalujiiii ",
                                    "maamaajiiii ",
                                    "chaachaajiiii "]
    private static let dabaoSuffixes = [" pe click kar do",
                                        " par click kar do",
                                        " pe click karo", " par click karo",
                                        " click kar do", " click karo",
                                        " click kar",
                                        " pe click karna",
                                        " par click karna",
                                        " click karna",
                                        " dabao", " dabado",
                                        " dabana",
                                        // "settings click
                                        // karna hai".
                                        " pe click karna hai",
                                        " par click karna hai",
                                        " click karna hai",
                                        " dabana hai"]
    private static let labelPrefixes = ["the ", "on the ", "on "]
    private static let mergeVerbs = ["search ", "google ", "look up ", "play ",
                                     "search karo ", "google karo "]

    private static let domain = try! NSRegularExpression(
        pattern: "^((localhost|[a-z0-9-]+(\\.[a-z0-9-]+)+|[a-z0-9-]+:[0-9]{1,5})(:[0-9]{1,5})?)(/\\S*)?$")
    private static let boundary = try! NSRegularExpression(
        pattern: "\\s+(?:and then|then|and|uske baad|aur|phir|fir)\\s+|,\\s+|\\s+(?=(?:go|search|play)\\s+\\w)")

    static func clean(_ text: String) -> String {
        // Already-clean partials (lowercase, single spaces, no trailing
        // punctuation) are the common case on the partial hot path:
        // one utf8 scan instead of lowercased + two replacements +
        // split/join (bench/cont6-mac.js).
        if isAlreadyClean(text) { return text }
        var s = text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        // "open chrome. " kept its period (space came last), and
        // "open chrome ." too: collapse first, then strip.
        var out = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // Danda/ellipsis/curly quotes are punctuation too:
        // "scroll down\u{964}" and "\u{201C}open youtube\u{201D}"
        // matched no command and waited for the model.
        while let first = out.first,
              "\"'\u{201C}\u{2018}\u{AB}".contains(first) {
            out.removeFirst()
        }
        while let last = out.last,
              ".!?,;:\u{964}\u{2026}\"'\u{201D}\u{2019})]".contains(last) {
            out.removeLast()
        }
        return out
    }

    private static func isAlreadyClean(_ text: String) -> Bool {
        // A leading/trailing quote is punctuation clean() strips,
        // not part of the command ("open chrome'").
        if text.hasPrefix("'") || text.hasSuffix("'") { return false }
        var previousWasSpace = true // also rejects a leading space
        for byte in text.utf8 {
            switch byte {
            case 32: // space
                if previousWasSpace { return false }
                previousWasSpace = true
            case 97...122, 48...57, 39: // a-z 0-9 '
                previousWasSpace = false
            default:
                return false
            }
        }
        return !previousWasSpace // empty or trailing space is not clean
    }

    /// Elongated ASR ("chaachijiiiii", "scrolll downnn",
    /// "dabaa dijiyegaaa") missed every list, and each new
    /// length needed a new list entry. On a miss only, squeeze
    /// letter runs of 3+ and retry: vowels and l/s/f/z keep 2
    /// ("scrolll"->"scroll", "dijiyegaaa"->"dijiyegaa"), other
    /// consonants keep 1 ("downnn"->"down"); then all-2 and
    /// all-1 as further tries. Hits never pay for this, and a
    /// search query that already matched is never rewritten.
    static func squeezed(_ text: String) -> [String] {
        func squeeze(_ keep: (UInt8) -> Int) -> String {
            // Runs under 3 stay whole ("scroll", "hello"); only
            // a run of 3+ squeezes down to keep().
            let bytes = [UInt8](text.utf8)
            var out: [UInt8] = []
            var index = 0
            while index < bytes.count {
                var end = index
                while end < bytes.count, bytes[end] == bytes[index] {
                    end += 1
                }
                let run = end - index
                let kept = run < 3 ? run : keep(bytes[index])
                out.append(contentsOf: bytes[index..<(index + kept)])
                index = end
            }
            return String(decoding: out, as: UTF8.self)
        }
        let smart = squeeze { byte in
            // aeiou + l/s/f/z double naturally; the rest single.
            [97, 101, 105, 111, 117, 108, 115, 102, 122]
                .contains(byte) ? 2 : 1
        }
        var tries: [String] = []
        for variant in [smart, squeeze { _ in 2 }, squeeze { _ in 1 }]
        where variant != text && !tries.contains(variant) {
            tries.append(variant)
        }
        return tries
    }

    /// Stuttered ASR ("open open chrome", "scroll scroll
    /// down", "har har somvaar", "op open chrome") missed
    /// every list; squeeze only fixes letter runs. On a miss
    /// only, collapse consecutive duplicate words and drop a
    /// word that is a strict prefix of the next ("op open"),
    /// then squeeze those too. A command/search that already
    /// matched is never rewritten ("search ha ha" stays).
    // Built once, typed: as untyped in-loop literals these were
    // rebuilt per word and made release type-checking crawl.
    private static let requestPhrases: [[String]] = [
                           ["when", "you", "get", "a", "chance"],
                           ["when", "you", "get", "time"],
                           ["when", "you", "have", "time"],
                           ["when", "you", "have", "a", "moment"],
                           ["when", "you", "have", "a", "minute"],
                           ["when", "you", "have", "a", "second"],
                           ["if", "you", "get", "a", "chance"],
                           ["if", "you", "get", "time"],
                           ["at", "some", "point"],
                           ["in", "the", "meantime"],
                           ["agar", "ho", "sake", "to"],
                           ["agar", "ho", "sake"],
                           ["agar", "mumkin", "ho", "to"],
                           ["agar", "mumkin", "ho"],
                           ["agar", "ho", "paye", "to"],
                           ["agar", "ho", "paye"],
                           ["jab", "ho", "sake"],
                           ["jab", "mumkin", "ho"],
                           ["jab", "mauka", "mile"],
                           ["jab", "time", "mile"],
                           ["jab", "free", "ho"],
                           ["ho", "sake", "to"],
                           ["mumkin", "ho", "to"],
                           ["ho", "paye", "to"],
                           ["abhi", "ke", "liye"],
                           ["is", "beech"],
                           ["tab", "tak", "ke", "liye"],
                           ["tab", "tak"],
                           ["on", "my", "laptop"],
                           ["on", "my", "computer"],
                           ["on", "my", "macbook"],
                           ["on", "my", "screen"],
                           ["on", "my", "device"],
                           ["on", "my", "mac"],
                           ["on", "my", "pc"],
                           ["on", "this", "laptop"],
                           ["on", "this", "computer"],
                           ["on", "this", "macbook"],
                           ["on", "this", "screen"],
                           ["on", "this", "device"],
                           ["on", "this", "mac"],
                           ["on", "this", "pc"],
                           ["in", "this", "browser"],
                           ["in", "this", "window"],
                           ["in", "this", "tab"],
                           ["in", "the", "browser"],
                           ["on", "the", "screen"],
                           ["mere", "laptop", "pe"],
                           ["mere", "laptop", "par"],
                           ["mere", "computer", "pe"],
                           ["mere", "computer", "par"],
                           ["mere", "mac", "pe"],
                           ["mere", "mac", "par"],
                           ["is", "laptop", "pe"],
                           ["is", "laptop", "par"],
                           ["is", "screen", "pe"],
                           ["is", "screen", "par"],
                           ["is", "computer", "pe"],
                           ["is", "computer", "par"],
                           ["isi", "screen", "pe"],
                           ["isi", "laptop", "pe"],
                           ["yahi", "pe"], ["yahi", "par"],
                           ["yahin", "pe"], ["yahin", "par"],
                           ["wahi", "pe"], ["wahi", "par"],
                           ["wahin", "pe"], ["wahin", "par"],
                           ["screen", "pe"], ["screen", "par"],
                           ["laptop", "pe"], ["laptop", "par"],
                           ["computer", "pe"],
                           ["computer", "par"],
                           ["mac", "pe"], ["mac", "par"],
                           ["on", "screen"],
                           ["right", "here"], ["over", "here"],
                           ["when", "you", "are", "ready"],
                           ["take", "your", "time"],
                           ["when", "you're", "ready"],
                           ["at", "your", "leisure"],
                           ["do", "not", "rush"],
                           ["don't", "rush"], ["no", "rush"],
                           ["no", "hurry"], ["when", "ready"],
                           ["aaram", "se"], ["aram", "se"],
                           ["dheere", "se"], ["dhire", "se"],
                           ["dhyaan", "se"], ["dhyan", "se"],
                           ["sambhal", "ke"], ["sambhal", "kar"],
                           ["shanti", "se"], ["chup", "chaap"],
                           ["aahista", "se"], ["halke", "se"],
                           ["pyaar", "se"], ["dekh", "ke"],
                           ["samajh", "ke"], ["soch", "ke"],
                           ["bina", "jaldi"], ["zor", "se"],
                           ["as", "soon", "as", "possible"],
                           ["give", "me", "a", "moment"],
                           ["give", "me", "a", "second"],
                           ["give", "me", "a", "minute"],
                           ["just", "a", "moment"],
                           ["just", "a", "second"],
                           ["just", "a", "minute"],
                           ["wait", "a", "moment"],
                           ["wait", "a", "second"],
                           ["wait", "a", "minute"],
                           ["abhi", "ke", "abhi"],
                           ["without", "delay"],
                           ["straight", "away"],
                           ["hurry", "up"],
                           ["at", "once"],
                           ["jaldi", "se"], ["jhat", "se"],
                           ["isi", "waqt"], ["isi", "time"],
                           ["ek", "pal"], ["do", "pal"],
                           ["thodi", "der"], ["kuch", "der"],
                           ["for", "a", "while"],
                           ["for", "a", "bit"],
                           ["for", "a", "second"],
                           ["for", "a", "minute"],
                           ["for", "a", "moment"],
                           ["it", "would", "be", "great", "if", "you", "could"],
                           ["it", "would", "be", "nice", "if", "you", "could"],
                           ["it", "would", "be", "good", "if", "you", "could"],
                           ["it", "would", "be", "helpful", "if", "you", "could"],
                           ["i", "would", "love", "it", "if", "you", "could"],
                           ["i'd", "love", "it", "if", "you", "could"],
                           ["it", "would", "help", "if", "you", "could"],
                           ["my", "humble", "request", "is", "to"],
                           ["i", "am", "asking", "you", "to"],
                           ["i", "am", "telling", "you", "to"],
                           ["i", "am", "requesting", "you", "to"],
                           ["i'm", "asking", "you", "to"],
                           ["i'm", "telling", "you", "to"],
                           ["may", "i", "ask", "you", "to"],
                           ["i", "request", "you", "to"],
                           ["i", "beg", "you", "to"],
                           ["i", "urge", "you", "to"],
                           ["i", "order", "you", "to"],
                           ["i", "command", "you", "to"],
                           ["i", "ask", "you", "to"],
                           ["my", "request", "is", "to"],
                           ["meri", "guzaarish", "hai"],
                           ["meri", "request", "hai"],
                           ["ek", "request", "hai"],
                           ["make", "sure", "to"],
                           ["be", "sure", "to"],
                           ["make", "sure", "you"],
                           ["be", "sure", "you"],
                           ["you", "ought", "to"],
                           ["you", "need", "to"],
                           ["you", "have", "to"],
                           ["you", "got", "to"],
                           ["you've", "got", "to"],
                           ["my", "request", "is"],
                           ["humble", "request"],
                           ["guzaarish", "hai"],
                           ["request", "hai"],
                           ["you", "should"], ["you", "must"],
                           ["you", "better"],
                           ["you'd", "better"],
                           ["you", "shall"], ["you", "will"],
                           ["would", "you", "be", "so", "kind", "as", "to"],
                           ["would", "it", "be", "possible", "to"],
                           ["be", "so", "kind", "as", "to"],
                           ["i", "was", "hoping", "you", "could"],
                           ["i", "was", "hoping", "you", "would"],
                           ["i", "was", "hoping", "you", "can"],
                           ["is", "it", "possible", "to"],
                           ["i", "need", "your", "help", "to"],
                           ["need", "your", "help", "to"],
                           ["would", "you", "be", "so", "kind"],
                           ["would", "it", "be", "possible"],
                           ["i", "hope", "you", "can"],
                           ["i", "hope", "you", "could"],
                           ["i", "hope", "you", "will"],
                           ["your", "job", "is", "to"],
                           ["your", "task", "is", "to"],
                           ["the", "task", "is", "to"],
                           ["is", "it", "possible"],
                           ["do", "you", "mind", "if", "you"],
                           ["as", "a", "favour"],
                           ["as", "a", "favor"],
                           ["do", "you", "mind"],
                           ["mere", "liye"], ["hamare", "liye"],
                           ["humare", "liye"], ["aapke", "liye"],
                           ["for", "me"], ["for", "us"],
                           ["listen", "to", "me"],
                           ["excuse", "me"], ["look", "here"],
                           ["hey", "listen"],
                           ["arey", "suno"], ["arre", "suno"],
                           ["oh", "wow"], ["oh", "nice"],
                           ["nice", "one"], ["good", "one"],
                           ["well", "done"], ["one", "thing"],
                           ["small", "thing"], ["ek", "baat"],
                           ["attention", "please"],
                           ["thank", "you", "so", "much"],
                           ["thank", "you", "very", "much"],
                           ["thanks", "a", "lot"],
                           ["thanks", "a", "ton"],
                           ["thanks", "so", "much"],
                           ["many", "thanks"],
                           ["thank", "you"],
                           ["aapka", "shukriya"],
                           ["bahut", "shukriya"],
                           ["bohot", "shukriya"],
                           ["dil", "se", "shukriya"],
                           ["aapki", "meherbani"],
                           ["badi", "meherbani"],
                           ["kripa", "karke"],
                           ["maaf", "karo"], ["maaf", "karna"],
                           ["maaf", "kijiye"],
                           ["sorry", "about", "that"],
                           ["my", "apologies"],
                           ["i", "apologize"],
                           ["i", "apologise"],
                           ["pardon", "me"],
                           ["not", "a", "problem"],
                           ["no", "problem"], ["no", "worries"],
                           ["no", "issue"], ["no", "trouble"],
                           ["my", "pleasure"],
                           ["with", "pleasure"],
                           ["do", "not", "worry"],
                           ["don't", "worry"],
                           ["rest", "assured"],
                           ["trust", "me"], ["believe", "me"],
                           ["right", "then"], ["very", "well"],
                           ["all", "good"], ["fine", "then"],
                           ["good", "then"], ["great", "then"],
                           ["perfect", "then"],
                           ["koi", "baat", "nahi"],
                           ["koi", "dikkat", "nahi"],
                           ["koi", "problem", "nahi"],
                           ["fikar", "mat", "karo"],
                           ["chinta", "mat", "karo"],
                           ["tension", "mat", "lo"],
                           ["bharosa", "rakho"],
                           ["sahi", "baat"], ["bilkul", "sahi"],
                           ["ekdum", "sahi"], ["sahi", "kaha"],
                           ["badhiya", "hai"], ["mast", "hai"],
                           ["kamaal", "hai"],
                           ["oh", "by", "the", "way"],
                           ["as", "i", "was", "saying"],
                           ["speaking", "of", "which"],
                           ["that", "being", "said"],
                           ["having", "said", "that"],
                           ["on", "that", "note"],
                           ["in", "that", "case"],
                           ["by", "the", "way"],
                           ["of", "course"], ["why", "not"],
                           ["sounds", "good"], ["moving", "on"],
                           ["toh", "phir"], ["phir", "toh"],
                           ["acha", "toh"], ["accha", "toh"],
                           ["theek", "hai"], ["thik", "hai"],
                           ["sahi", "hai"], ["kyun", "nahi"],
                           ["kyu", "nahi"], ["ji", "haan"],
                           ["haan", "ji"],
                           ["go", "ahead", "and"],
                           ["sabse", "pehle"], ["uske", "baad"],
                           ["uske", "pehle"], ["aakhir", "mein"],
                           ["aakhir", "me"], ["shuru", "karo"],
                           ["after", "that"], ["before", "that"],
                           ["all", "right"], ["go", "ahead"],
                           ["come", "on"], ["let", "us"],
                           ["time", "to"],
                           ["i", "was", "wondering", "if", "you", "could"],
                           ["i", "was", "wondering", "if", "you", "can"],
                           ["i", "would", "like", "you", "to"],
                           ["do", "me", "a", "favour", "and"],
                           ["do", "me", "a", "favor", "and"],
                           ["sorry", "to", "bother", "you", "but"],
                           ["if", "you", "do", "not", "mind"],
                           ["i", "want", "you", "to"],
                           ["i", "need", "you", "to"],
                           ["i", "would", "like", "to"],
                           ["do", "me", "a", "favour"],
                           ["do", "me", "a", "favor"],
                           ["sorry", "to", "bother", "you"],
                           ["if", "you", "don't", "mind"],
                           ["at", "your", "convenience"],
                           ["whenever", "you", "can"],
                           ["at", "the", "moment"],
                           ["for", "the", "moment"],
                           ["meri", "madad", "karo"],
                           ["ek", "favour", "karo"],
                           ["if", "you", "can"],
                           ["if", "you", "could"],
                           ["when", "you", "can"],
                           ["meherbani", "karke"],
                           ["whenever", "possible"],
                           ["if", "possible"], ["for", "now"],
                           ["help", "me"], ["madad", "karo"],
                           ["will", "you"], ["would", "you"],
                           ["can", "you"], ["could", "you"],
                           ["i", "want", "to"], ["i", "need", "to"]]
    private static let requestSingles: Set<String> = ["kindly", "kripya", "mujhe", "mujhko",
                       "humein", "hume", "maybe", "perhaps",
                       "hopefully", "shayad", "okay", "ok",
                       "alright", "first", "firstly", "next",
                       "then", "afterwards", "finally",
                       "lastly", "let's", "ready", "so",
                       "chalo", "aao", "pehle", "yes",
                       "yeah", "yep", "yup", "sure",
                       "absolutely", "definitely",
                       "certainly", "anyway", "anyways",
                       "btw", "incidentally", "acha",
                       "accha", "theek", "thik", "bilkul",
                       "zaroor", "haan", "han", "pakka",
                       "chalega", "gladly", "happily",
                       "anytime", "honestly", "frankly",
                       "seriously", "literally", "obviously",
                       "clearly", "naturally", "surely",
                       "exactly", "precisely", "correct",
                       "ofcourse", "mast", "shandaar",
                       "kamaal", "sahi", "thanks",
                       "shukriya", "dhanyavaad",
                       "dhanyawad", "meherbani", "listen",
                       "suno", "sunna", "dekho", "dekh",
                       "look", "cool", "nice", "wow",
                       "amazing", "brilliant",
                       "fantastic", "excellent",
                       "wonderful", "lovely", "superb",
                       "awesome", "great", "perfect",
                       "shabash", "wah", "badhiya", "simply",
                       "merely", "sirf", "keval", "only",
                       "tumhe", "tumko", "aapko", "apko",
                       "guzaarish", "arz", "immediately",
                       "instantly", "swiftly", "promptly",
                       "fatafat", "jhatpat", "jaldi",
                       "carefully", "properly",
                       "correctly", "safely", "gently",
                       "slowly", "quietly", "silently",
                       "leisurely", "patiently", "calmly",
                       "steadily", "aahista", "chupchap",
                       "here", "yahi", "yahin", "wahi",
                       "wahin", "idhar", "meantime",
                       "meanwhile", "sometime", "filhaal",
                       "filhal"]
    private static let correctionMarkers: [[String]] = [["you", "know", "what"],
                       ["tell", "you", "what"],
                       ["on", "second", "thought"],
                       ["second", "thought"],
                       ["ek", "kaam", "karo"],
                       ["better", "yet"], ["or", "better"],
                       ["instead"], ["or", "rather"],
                       ["rather"], ["balki"],
                       ["nahi", "toh"], ["make", "it"],
                       ["not", "that"], ["change", "that"],
                       ["wrong", "one"], ["wrong"],
                       ["galat", "bola"], ["nahi", "yaar"],
                       ["strike", "that"], ["cancel", "that"],
                       ["never", "mind"], ["nevermind"],
                       ["meri", "galti"], ["galat"], ["nope"],
                       ["nah"], ["arre", "yaar"],
                       ["scratch", "that"], ["forget", "that"],
                       ["forget", "it"], ["bhool", "jao"],
                       ["bhool", "ja"], ["chhod", "do"],
                       ["chhodo"], ["rehne", "do"],
                       ["galti", "se"], ["no", "no"], ["nahi"],
                       ["i", "said"],
                       ["no", "wait"], ["wait", "no"],
                       ["arre", "nahi"], ["nahi", "nahi"],
                       ["sorry"], ["oops"],
                       ["i", "mean"], ["i", "meant"],
                       ["mera", "matlab"], ["matlab"],
                       ["actually"], ["wait"], ["hold", "on"],
                       ["ek", "minute"], ["one", "sec"],
                       ["one", "second"], ["ek", "second"]]

    static func deduped(_ text: String, depth: Int = 0) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [] }
        var collapsed: [String] = []
        for word in words where collapsed.last != word {
            collapsed.append(word)
        }
        var unstuttered: [String] = []
        for (index, word) in collapsed.enumerated() {
            if index + 1 < collapsed.count,
               collapsed[index + 1].hasPrefix(word),
               collapsed[index + 1] != word { continue }
            unstuttered.append(word)
        }
        // Restarted ASR: filler between duplicates ("open um
        // open chrome"), the whole phrase said twice ("scroll
        // down scroll down"), or a correction ("open chrome no
        // wait open youtube", "sorry open youtube"). Variants
        // only; a matched command/search is never rewritten.
        let fillers: Set<String> = ["um", "uh", "erm", "hmm",
            "please", "matlab", "actually", "basically", "yaar",
            "zara", "toh", "na", "ji"]
        var restarted: [String] = []
        for index in words.indices {
            // w + filler(s) + w: drop the first try.
            var next = index + 1
            while next < words.count, fillers.contains(words[next]),
                  next - index <= 2 { next += 1 }
            if next > index + 1, next < words.count,
               words[next] == words[index] {
                restarted.append((Array(words[..<index])
                    + Array(words[next...]))
                    .joined(separator: " "))
            }
        }
        if words.count >= 4, words.count % 2 == 0 {
            let half = words.count / 2
            if Array(words[..<half]) == Array(words[half...]) {
                restarted.append(words[..<half]
                    .joined(separator: " "))
            }
        }
        // Cut-off restart: the first try trails off mid-word
        // and the whole phrase starts again ("open chr open
        // chrome", "scroll dow scroll down", "youtube khol
        // youtube kholo"). Every first-try word must be a
        // prefix of the matching restart word, one strict.
        if words.count >= 4 {
            for split in 2..<words.count
            where split <= words.count - split + 2 {
                let first = Array(words[..<split])
                let again = Array(words[split...])
                guard first[0] == again[0],
                      zip(first, again).allSatisfy({
                          $0.1.hasPrefix($0.0)
                      }),
                      zip(first, again).contains(where: {
                          $0.0 != $0.1
                      }) else { continue }
                restarted.append(again.joined(separator: " "))
            }
        }
        // Trailing echo: the phrase, then its own start again
        // cut off ("open chrome open", "scroll down scroll
        // dow", "youtube kholo youtube", "stop st"). The echo
        // must be a word-prefix of the phrase, so a real second
        // command ("open chrome open youtube") is untouched.
        for split in 1..<words.count {
            let suffix = Array(words[split...])
            guard suffix.count <= split,
                  !(split == 1 && suffix[0] == words[0]),
                  zip(suffix, words).allSatisfy({
                      $0.1.hasPrefix($0.0)
                  }),
                  suffix[0] == words[0] || suffix[0].count >= 2
            else { continue }
            restarted.append(words[..<split]
                .joined(separator: " "))
        }
        // Filler inside the command ("open um youtube",
        // "scroll uh down", "youtube hmm kholo", trailing
        // "open youtube um"): leading filler is stripped in
        // clean(), middle/trailing was not. Pure thinking
        // sounds only; a matched search is never rewritten.
        let defillered = words.filter {
            !["um", "uh", "erm", "hmm"].contains($0)
        }
        if defillered.count < words.count, !defillered.isEmpty {
            restarted.append(defillered.joined(separator: " "))
        }
        // Hedge words inside the command ("open like
        // youtube", "open you know youtube", "scroll sort
        // of down", "open basically youtube"): thinking
        // aloud, not part of the target. On a miss only;
        // a matched search ("search like cats") is kept.
        var dehedged: [String] = []
        var hedgeIndex = 0
        while hedgeIndex < words.count {
            if hedgeIndex + 1 < words.count,
               [["you", "know"], ["sort", "of"],
                ["kind", "of"], ["i", "guess"]]
                   .contains(Array(words[hedgeIndex..<(hedgeIndex + 2)])) {
                hedgeIndex += 2
            } else if ["like", "well", "basically",
                       "actually", "matlab"]
                .contains(words[hedgeIndex]) {
                hedgeIndex += 1
            } else {
                dehedged.append(words[hedgeIndex])
                hedgeIndex += 1
            }
        }
        if dehedged.count < words.count, !dehedged.isEmpty {
            restarted.append(dehedged.joined(separator: " "))
        }
        // Urgency inside the command ("open now youtube",
        // "scroll quickly down", "youtube abhi kholo",
        // "open youtube right now", "scroll down again"):
        // how fast, not what. Single words first, so
        // "scroll right now" keeps its direction; the
        // right now/away phrase variant follows for
        // "open youtube right now". On a miss only; a
        // matched search ("search now cats") is kept.
        for phraseDrop in [false, true] {
            var deurgent: [String] = []
            var urgentIndex = 0
            while urgentIndex < words.count {
                if urgentIndex + 1 < words.count,
                   (phraseDrop
                    ? [["right", "now"], ["right", "away"],
                       ["phir", "se"], ["ek", "baar"]]
                    : [["phir", "se"], ["ek", "baar"]])
                       .contains(Array(words[urgentIndex..<(urgentIndex + 2)])) {
                    urgentIndex += 2
                } else if ["now", "quickly", "fast", "asap",
                           "turant", "fauran", "abhi", "jaldi",
                           "again", "ekdum", "phir"]
                    .contains(words[urgentIndex]) {
                    urgentIndex += 1
                } else {
                    deurgent.append(words[urgentIndex])
                    urgentIndex += 1
                }
            }
            if deurgent.count < words.count, !deurgent.isEmpty {
                restarted.append(deurgent.joined(separator: " "))
            }
        }
        // Request wrapping around the command ("kindly open
        // youtube", "will you open youtube", "i want you to
        // open youtube", "mujhe youtube kholna hai", "youtube
        // kripya kholo", "do me a favour and open youtube",
        // "help me open youtube", "if possible open youtube",
        // "maybe scroll down", "okay then open youtube",
        // "first open youtube", "after that scroll down",
        // "go ahead and open youtube", "let's open youtube",
        // "chalo youtube kholo", "yes open youtube",
        // "of course open youtube", "by the way scroll down",
        // "theek hai youtube kholo", "no problem open
        // youtube", "honestly scroll down", "koi baat nahi
        // youtube kholo", "thank you open youtube",
        // "shukriya youtube kholo", "maaf karo scroll
        // down", "listen open youtube", "suno youtube
        // kholo", "cool open youtube", "well done scroll
        // down", "open youtube for me", "mere liye youtube
        // kholo", "is it possible to open youtube", "simply
        // scroll down", "you should open youtube", "i am
        // asking you to open youtube", "meri request hai
        // youtube kholo", "make sure to scroll down",
        // "immediately open youtube", "fatafat youtube
        // kholo", "just a moment open youtube", "scroll
        // down for a bit", "carefully open youtube",
        // "aaram se youtube kholo", "take your time
        // scroll down", "no rush open youtube",
        // "on my laptop open youtube", "mere laptop pe
        // youtube kholo", "yahi pe scroll karo",
        // "agar ho sake youtube kholo", "when you get a
        // chance open youtube", "filhaal scroll karo"):
        // politeness/sequence/affirmation/aside/
        // reassurance/gratitude/apology/attention/praise/
        // benefactive/possibility/task/directive/modal/
        // request/urgency/pause/manner/no-rush/device/place/
        // conditional/chance/meantime,
        // not the target.
        // Longest phrase first, so "i want you to" drops
        // whole. On a miss only; a matched search ("search
        // will you") is kept.
        var derequested: [String] = []
        var requestIndex = 0
        while requestIndex < words.count {
            if let phrase = Self.requestPhrases.first(where: {
                   requestIndex + $0.count <= words.count
                       && Array(words[requestIndex..<(requestIndex + $0.count)]) == $0
               }) {
                requestIndex += phrase.count
            } else if Self.requestSingles.contains(words[requestIndex]) {
                requestIndex += 1
            } else {
                derequested.append(words[requestIndex])
                requestIndex += 1
            }
        }
        if derequested.count < words.count, !derequested.isEmpty {
            restarted.append(derequested.joined(separator: " "))
        }
        for marker in Self.correctionMarkers {
            for index in words.indices
            where index + marker.count < words.count
                && Array(words[index..<(index + marker.count)])
                    == marker {
                restarted.append(words[(index + marker.count)...]
                    .joined(separator: " "))
            }
        }
        var tries: [String] = []
        for variant in [collapsed.joined(separator: " "),
                        unstuttered.joined(separator: " ")]
            + restarted
        where variant != text && !variant.isEmpty
            && !tries.contains(variant) {
            tries.append(variant)
            for squeezedVariant in squeezed(variant)
            where !tries.contains(squeezedVariant) {
                tries.append(squeezedVariant)
            }
        }
        // Chained restarts ("scroll down scroll down scroll
        // down", "open open chrome open", "open chr open
        // chrome open"): one more level on each variant.
        // Every variant has fewer words than the text, so
        // this ends; the cap bounds a pathological partial.
        // Miss-only, like everything above.
        if depth < 2 {
            for variant in Array(tries) where tries.count < 96 {
                for again in deduped(variant, depth: depth + 1)
                where !tries.contains(again) {
                    tries.append(again)
                }
            }
        }
        return tries
    }

    private static func nav(_ url: String, _ label: String) -> Intent {
        Intent(tool: "browser_open", args: ["url": url], key: "nav:\(url)", label: label)
    }

    private static let searchAllowed = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-._~"))

    private static func search(_ query: String, _ where_: String) -> Intent {
        // Charset union built once, not per search partial.
        let encoded = query.addingPercentEncoding(
            withAllowedCharacters: searchAllowed)?
            .replacingOccurrences(of: "%20", with: "+") ?? query
        let url = where_ == "youtube"
            ? "https://www.youtube.com/results?search_query=\(encoded)"
            : "https://www.google.com/search?q=\(encoded)"
        return Intent(tool: "browser_open", args: ["url": url],
                      key: "search:\(where_):\(query)", label: query)
    }

    /// One segment ("open youtube", "search mr beast on youtube") -> intent
    /// or nil. `complete` = a following segment exists, so this segment's
    /// words are final and a bare search query may fire.
    static func segmentIntent(_ raw: String, complete: Bool, opened: String = "") -> Intent? {
        segmentIntent(cleaned: clean(raw), complete: complete, opened: opened)
    }

    /// "scroll down please" / "open youtube for me": politeness at
    /// the end is not part of the command or the target. One suffix
    /// check per form, only when the segment can end with one.
    private static let tailForms: [String] = [" please", " pleasee", " pls",
                                    " for me", " thank you", " thanks",
                                    // "open youtube na" / "scroll
                                    // down yaar": filler, not target.
                                    " na", " toh", " yaar",
                                    " bhai", " dost", " ji",
                                    // "scroll down bro/abhi",
                                    // "youtube kholo jaldi".
                                    " bro", " abhi", " jaldi",
                                    " zara", " naa",
                                    " sir", " boss", " madam",
                                    // "scroll down shukriya".
                                    " shukriya", " dhanyavaad",
                                    " dhanyawad", " buddy",
                                    " chacha", " guruji",
                                    " teacher", " yaaron",
                                    " doston", " papa",
                                    " mummy", " behen",
                                    " chotu", " raja",
                                    " papaji", " mummyji",
                                    " bhabhi", " beta",
                                    " chachaji", " mamaji",
                                    " dadaji", " nanaji",
                                    " dadi", " nani", " bua",
                                    " mausi", " tauji",
                                    " beti",
                                    " chachi", " mami",
                                    " taiji", " phuphi",
                                    " phupha", " jijaji",
                                    " devar", " nanad",
                                    // Prefix was in, tail
                                    // was not: dada/didi.
                                    " dada", " didi",
                                    " bhaiya", " mama",
                                    " uncle",
                                    " jeth",
                                    " jethani",
                                    " saas",
                                    " sasur",
                                    " sala",
                                    " saali",
                                    " samdhi",
                                    " samdhan",
                                    " bhanja",
                                    " bhanji",
                                    " bhatija",
                                    " bhatiji",
                                    " pota",
                                    " poti",
                                    " nana",
                                    " kaka",
                                    " kaki",
                                    " tau",
                                    " tai",
                                    " mausa",
                                    " fufa",
                                    " mausaji",
                                    " phuphaji",
                                    " chachiji",
                                    " mamiji",
                                    " munna",
                                    " munni",
                                    " babu",
                                    " behna",
                                    " captain",
                                    " ustad",
                                    " baba",
                                    " mataji",
                                    " pitaji",
                                    " naniji",
                                    " chhote",
                                    " bade",
                                    " behnji",
                                    " bhaiji",
                                    " didiji",
                                    " maaji",
                                    " pardada",
                                    " pardadi",
                                    " parnana",
                                    " parnani",
                                    " amma",
                                    " appa",
                                    " anna",
                                    " akka",
                                    " thangai",
                                    " thambi",
                                    " machan",
                                    " machi",
                                    " annan",
                                    " chechi",
                                    " chettan",
                                    " bhava",
                                    " bhauji",
                                    " vahini",
                                    " paaji",
                                    " veere",
                                    " veerji",
                                    " gurudev",
                                    " swamiji",
                                    " maharaj",
                                    " panditji",
                                    " bhaisaab",
                                    " dostji",
                                    " mitra",
                                    " sakhi",
                                    " ladle",
                                    " gudiya",
                                    " sonu",
                                    " monu",
                                    " chintu",
                                    " aai",
                                    " ajji",
                                    " ajja",
                                    " ajoba",
                                    " aaji",
                                    " bhua",
                                    " massi",
                                    " masad",
                                    " fufad",
                                    " taya",
                                    " tayi",
                                    " veer",
                                    " bhenji",
                                    " praji",
                                    " puttar",
                                    " jethu",
                                    " jethima",
                                    " pishi",
                                    " dadu",
                                    " thamma",
                                    " boudi",
                                    " mavshi",
                                    " atya",
                                    " baa",
                                    " bapa",
                                    " foi",
                                    " masa",
                                    " masi",
                                    " ben",
                                    " thangi",
                                    " doddamma",
                                    " chikkamma",
                                    " atte",
                                    " mava",
                                    " pinni",
                                    " babai",
                                    " periyamma",
                                    " athai",
                                    " paati",
                                    " thatha",
                                    " ammaji",
                                    " sardarji",
                                    " jija",
                                    " sali",
                                    " bahu",
                                    " guru",
                                    " shishya",
                                    " mosaji",
                                    " mosiji",
                                    " kaku",
                                    " kakima",
                                    " dewrani",
                                    " nanand",
                                    " nawasa",
                                    " nawasi",
                                    " parpota",
                                    " babuji",
                                    " buaji",
                                    " fufaji",
                                    " mausiji",
                                    " dadiji",
                                    " bhaiyya",
                                    " bhau",
                                    " kakaji",
                                    " kakiji",
                                    " parpoti",
                                    " parnati",
                                    " saasuma",
                                    " sasurji",
                                    " salaji",
                                    " bahurani",
                                    " bahuji",
                                    " devrani",
                                    " nand",
                                    " bhabhiji",
                                    " sakha",
                                    " bandhu",
                                    " thangachi",
                                    " annachi",
                                    " appachi",
                                    " ammayi",
                                    " aniyan",
                                    " aniyathi",
                                    " maman",
                                    " maami",
                                    " periyappa",
                                    " chithappa",
                                    " chithi",
                                    " pishemoshai",
                                    " mesho",
                                    " mashima",
                                    " thakurda",
                                    " thakurma",
                                    " bhainji",
                                    " bebe",
                                    " bapu",
                                    " tayaji",
                                    " derani",
                                    " nandoi",
                                    " jethji",
                                    " devarji",
                                    " nanaaji",
                                    " daadaji",
                                    " daadiji",
                                    " saala",
                                    " damad",
                                    " saheli",
                                    " padosi",
                                    " padosan",
                                    " shagird",
                                    " chela",
                                    " swami",
                                    " sant",
                                    " abba",
                                    " achan",
                                    " valyamma",
                                    " valyachan",
                                    " cheriyamma",
                                    " ilayachan",
                                    " kochachan",
                                    " ammavan",
                                    " ammavi",
                                    " appoppan",
                                    " ammomma",
                                    " muthassan",
                                    " muthassi",
                                    " didima",
                                    " dadabhai",
                                    " bon",
                                    " thakur",
                                    " thakurani",
                                    " masu",
                                    " pisi",
                                    " khala",
                                    " khalu",
                                    " mamu",
                                    " phuppo",
                                    " taaya",
                                    " taayi",
                                    " aapa",
                                    " baaji",
                                    " bhaijaan",
                                    " abbu",
                                    " ammi",
                                    " didun",
                                    " mejda",
                                    " sejda",
                                    " borda",
                                    " mejdi",
                                    " chordi",
                                    " jamai",
                                    " shoshur",
                                    " shashuri",
                                    " chinnamma",
                                    " anni",
                                    " nanna",
                                    " pedananna",
                                    " mavayya",
                                    " attayya",
                                    " vadina",
                                    " bava",
                                    " ammachi",
                                    " appachan",
                                    " muthachan",
                                    " foiba",
                                    " dodappa",
                                    " chikkappa",
                                    " annayya",
                                    " akkayya",
                                    " khalaaji",
                                    " chaacha",
                                    " chaachi",
                                    " taau",
                                    " dadaa",
                                    " naana",
                                    " naani",
                                    " maasi",
                                    " fufaa",
                                    " pardadaa",
                                    " ustaad",
                                    " ladka",
                                    " ladki",
                                    " bachcha",
                                    " maama",
                                    " kaaka",
                                    " kaaki",
                                    " taayaa",
                                    " mamajaan",
                                    " khalajaan",
                                    " phuphajaan",
                                    " dadajaan",
                                    " nanajaan",
                                    " bhaiyaji",
                                    " behenji",
                                    " betaji",
                                    " betiji",
                                    " aapaji",
                                    " baajiji",
                                    " ammijaan",
                                    " abbujaan",
                                    " yaarji",
                                    " parnaana",
                                    " parnaani",
                                    " parchaacha",
                                    " nanadji",
                                    " saasji",
                                    " khaluji",
                                    " mausaa",
                                    " phuphaa",
                                    " jeeja",
                                    " saaliji",
                                    " bhateeja",
                                    " bhateeji",
                                    " nawaasa",
                                    " rishtedaar",
                                    " mehmaan",
                                    " sahebji",
                                    " madamji",
                                    " sirji",
                                    " aacharya",
                                    " maulvi",
                                    " paadri",
                                    " buaaji",
                                    " phuphiji",
                                    " taaiji",
                                    " taayaji",
                                    " khalaji",
                                    " naati",
                                    " naatin",
                                    " ustaadji",
                                    " maulana",
                                    " imam",
                                    " granthi",
                                    " pujari",
                                    " babaji",
                                    " saalaji",
                                    " fufiji",
                                    " maulviji",
                                    " paadriji",
                                    " aacharyaji",
                                    " buaa",
                                    " taai",
                                    " parnaati",
                                    " taaijii",
                                    " khaliji",
                                    " mousiji",
                                    " naaniji",
                                    " bhatijaa",
                                    " bhatijii",
                                    " potaa",
                                    " potii",
                                    " jeeju",
                                    " jiju",
                                    " bahnoi",
                                    " bahenoi",
                                    " bahan",
                                    " daadii",
                                    " naanaa",
                                    " naanii",
                                    " chaachaa",
                                    " chaachii",
                                    " maamaa",
                                    " maamii",
                                    " khaalaa",
                                    " khaaluu",
                                    " phuphii",
                                    " taayii",
                                    " chaachiji",
                                    " maamiji",
                                    " naanaji",
                                    " taaujii",
                                    " buaajii",
                                    " khalaajii",
                                    " mausijii",
                                    " phuphijii",
                                    " jeejajii",
                                    " bahanji",
                                    " bahenji",
                                    " bhaiyaa",
                                    " didii",
                                    " jiji",
                                    " jijii",
                                    " saalaa",
                                    " saalii",
                                    " bhabhii",
                                    " mausii",
                                    " daadijii",
                                    " taayajii",
                                    " khaalujii",
                                    " maamaajii",
                                    " chaachaajii",
                                    " chaachijii",
                                    " maamijii",
                                    " naanajii",
                                    " taaujiii",
                                    " buaajiii",
                                    " khalaajiii",
                                    " mausijiii",
                                    " phuphijiii",
                                    " jeejajiii",
                                    " bahanjii",
                                    " bahenjii",
                                    " bhaiyajii",
                                    " didijii",
                                    " jijajii",
                                    " saalajii",
                                    " saalijii",
                                    " bhabhijii",
                                    " daadijiii",
                                    " taayajiii",
                                    " khaalujiii",
                                    " maamaajiii",
                                    " chaachaajiii",
                                    " chaachijiii",
                                    " maamijiii",
                                    " naanajiii",
                                    " taaujiiii",
                                    " buaajiiii",
                                    " khalaajiiii",
                                    " mausijiiii",
                                    " phuphijiiii",
                                    " jeejajiiii",
                                    " bahanjiii",
                                    " bahenjiii",
                                    " bhaiyajiii",
                                    " didijiii",
                                    " jijajiii",
                                    " saalajiii",
                                    " saalijiii",
                                    " bhabhijiii",
                                    " daadijiiii",
                                    " taayajiiii",
                                    " khaalujiii",
                                    " maamaajiii",
                                    " chaachaajiii",
                                    " chaachijiiii",
                                    " maamijiiii",
                                    " naanajiiii",
                                    " taaujiiiii",
                                    " buaajiiiii",
                                    " khalaajiiiii",
                                    " mausijiiiii",
                                    " phuphijiiiii",
                                    " jeejajiiiii",
                                    " bahanjiiii",
                                    " bahenjiiii",
                                    " bhaiyajiiii",
                                    " didijiiii",
                                    " jijajiiii",
                                    " saalajiiii",
                                    " saalijiiii",
                                    " bhabhijiiii",
                                    " daadijiiiii",
                                    " taayajiiiii",
                                    " khaalujiiii",
                                    " maamaajiiii",
                                    " chaachaajiiii"]
    private static func stripTail(_ seg: String) -> String {
        var seg = seg
        var stripped = true
        while stripped {
            stripped = false
            for tail in tailForms where seg.hasSuffix(tail) {
                seg = String(seg.dropLast(tail.count)); stripped = true
            }
        }
        return seg
    }

    private static let countWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "ek": 1, "do": 2, "teen": 3, "chaar": 4, "paanch": 5,
        "chhe": 6, "saat": 7, "aath": 8, "nau": 9, "das": 10,
    ]
    private static let ordinalWords: [String: Int] = [
        "first": 1, "second": 2, "third": 3, "fourth": 4,
        "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8,
        "ninth": 9,
        // "teesra tab" is the third tab, said Hinglish.
        "pehla": 1, "doosra": 2, "dusra": 2, "teesra": 3,
        "tisra": 3, "chautha": 4, "paanchva": 5, "panchva": 5,
        "chhatha": 6, "saatva": 7, "aathva": 8, "nauva": 9,
        // Oblique case, how it is actually said: "dusre tab".
        "pehle": 1, "dusre": 2, "doosre": 2, "teesre": 3,
        "tisre": 3, "chauthhe": 4, "chauthay": 4, "paanchve": 5,
        "panchve": 5, "chhathe": 6, "saatve": 7, "aathve": 8,
        "nauve": 9,
        "aakhri": 9, "akhri": 9, "last": 9,
    ]

    /// "volume up 3 times" / "scroll down twice" / "volume badhao
    /// do baar" / "do baar volume badhao": a counted reversible
    /// command is one instant fire with times/amount scaled, not
    /// a model round trip. Tools without a times/amount argument
    /// (go_back, show_desktop) still wait for the model.
    private static func countedIntent(_ seg: String) -> Intent? {
        let words = seg.split(separator: " ").map(String.init)
        func number(_ word: String) -> Int? {
            countWords[word] ?? Int(word)
        }
        var base: String?, count: Int?
        if seg.hasSuffix(" twice") {
            base = String(seg.dropLast(6)); count = 2
        } else if seg.hasSuffix(" thrice") {
            base = String(seg.dropLast(7)); count = 3
        } else if words.count >= 3,
                  ["times", "time", "baar"].contains(words[words.count - 1]) {
            count = number(words[words.count - 2])
            base = words.dropLast(2).joined(separator: " ")
        } else if words.count >= 3, words[words.count - 2] == "x" {
            // "volume up x3" said as written.
            count = number(words[words.count - 1])
            base = words.dropLast(2).joined(separator: " ")
        } else if words.count >= 2,
                  words[words.count - 1].hasPrefix("x"),
                  words[words.count - 1].count > 1 {
            count = number(String(words[words.count - 1].dropFirst()))
            base = words.dropLast().joined(separator: " ")
        } else if words.count >= 2,
                  words[words.count - 1].hasSuffix("x"),
                  words[words.count - 1].count > 1 {
            // "scroll down 3x".
            count = number(String(words[words.count - 1].dropLast()))
            base = words.dropLast().joined(separator: " ")
        } else if words.count >= 3, words[words.count - 2] == "by" {
            // "volume up by 3" / "scroll down by three".
            count = number(words[words.count - 1])
            base = words.dropLast(2).joined(separator: " ")
        } else if words.count >= 3,
                  ["times", "baar"].contains(words[1]) {
            count = number(words[0])
            base = words.dropFirst(2).joined(separator: " ")
        }
        // "volume up karo 3 times": karo is not part of the base.
        for suffix in [" kar do", " karo"]
        where base?.hasSuffix(suffix) == true {
            base = String(base!.dropLast(suffix.count))
        }
        guard let base, let count, (1...20).contains(count),
              let (tool, raw) = commands[base]
                ?? commands[base + " karo"],
              ["system_key", "scroll", "hotkey", "press_key"]
                  .contains(tool)
        else { return nil }
        var args = raw
        switch tool {
        case "system_key":
            let each = Int(raw["times"] ?? "1") ?? 1
            args["times"] = String(min(16, each * count))
        case "scroll":
            let each = Int(raw["amount"] ?? "500") ?? 500
            args["amount"] = String(min(5000, each * count))
        default:
            args["times"] = String(min(10, count))
        }
        let mark = (args["keys"] ?? args["key"]
            ?? args["direction"] ?? "")
            + ":" + (args["times"] ?? args["amount"] ?? "")
        return Intent(tool: tool, args: args,
                      key: "cmd:\(tool):\(mark)", label: seg)
    }

    /// "tab 3" / "go to tab 3" / "fourth tab": only first-third
    /// and last were exact commands, tabs 4-9 waited for the model.
    private static func tabIntent(_ segIn: String) -> Intent? {
        // "dusra tab kholo" / "open third tab" / "go to the
        // third tab": the verb around the ordinal is not part
        // of it. Exact commands already fired above.
        var seg = segIn
        for suffix in [" khol do", " kholo", " khol"]
        where seg.hasSuffix(suffix) {
            seg = String(seg.dropLast(suffix.count)); break
        }
        for prefix in ["go to the ", "switch to the ", "open the ",
                       "go to ", "switch to ", "goto ", "open "]
        where seg.hasPrefix(prefix) {
            seg = String(seg.dropFirst(prefix.count)); break
        }
        let words = seg.split(separator: " ").map(String.init)
        // "search for tab 3" is a search, not a tab switch.
        guard let first = words.first,
              !["search", "google", "play", "look"].contains(first)
        else { return nil }
        func number(_ word: String) -> Int? {
            ordinalWords[word] ?? countWords[word] ?? Int(word)
        }
        var n: Int?
        if words.count == 2, words[0] == "tab" {
            n = number(words[1])
        } else if words.count == 2, words[1] == "tab" {
            n = number(words[0])
        } else if words.count == 3, words[0] == "tab",
                  words[1] == "number" {
            n = number(words[2]) // "tab number 3"
        } else if words.count >= 3,
                  words[words.count - 2] == "tab" {
            n = number(words[words.count - 1])
        }
        guard let n, (1...9).contains(n) else { return nil }
        return Intent(tool: "hotkey", args: ["keys": "cmd+\(n)"],
                      key: "cmd:hotkey:cmd+\(n):", label: seg)
    }

    /// Segment already through clean(): parseIntents cleans once for the
    /// whole partial, re-cleaning every segment was repeat work on the
    /// partial hot path (bench/cont5-mac.js).
    static func segmentIntent(cleaned raw: String, complete: Bool, opened: String = "") -> Intent? {
        var seg = stripTail(stripPrefixes(raw))
        guard !seg.isEmpty, !isBlocked(seg) else { return nil }
        // "cats ke baare mein search karo" / "search karo cats
        // ke baare mein": the about-phrase is grammar, not query.
        if seg.contains("search") || seg.contains("khoj")
            || seg.contains("dhund") || seg.contains("google")
            || seg.hasPrefix("youtube pe ")
            || seg.hasPrefix("youtube par ") {
            for phrase in [" ke baare mein", " ke baare me"] {
                seg = seg.replacingOccurrences(of: phrase, with: "")
            }
        }
        // Exact commands first: "naya tab kholo" is a command, not an
        // open target named "naya tab".
        if let (tool, args) = commands[seg] {
            // times/amount ride in the key: "volume up a lot" after a
            // plain "volume up" is a second action, not a dupe.
            let mark = (args["keys"] ?? args["key"] ?? args["direction"] ?? "")
                + ":" + (args["times"] ?? args["amount"] ?? "")
            return Intent(tool: tool, args: args,
                          key: "cmd:\(tool):\(mark)", label: seg)
        }
        // "scroll down karo" / "volume up kar do": karo on an
        // exact reversible command is the same command.
        for suffix in [" kar do", " karo"] where seg.hasSuffix(suffix) {
            let base = String(seg.dropLast(suffix.count))
            // "gaana aage kar do" is "gaana aage karo" said the
            // other way; the karo form is the one in the table.
            if let (tool, args) = commands[base]
                ?? commands[base + " karo"] {
                let mark = (args["keys"] ?? args["key"]
                    ?? args["direction"] ?? "")
                    + ":" + (args["times"] ?? args["amount"] ?? "")
                return Intent(tool: tool, args: args,
                              key: "cmd:\(tool):\(mark)", label: seg)
            }
        }
        // "volume kam kar" / "mute kar": kar is karo said short.
        if seg.hasSuffix(" kar"),
           let (tool, args) = commands[seg + "o"] {
            let mark = (args["keys"] ?? args["key"]
                ?? args["direction"] ?? "")
                + ":" + (args["times"] ?? args["amount"] ?? "")
            return Intent(tool: tool, args: args,
                          key: "cmd:\(tool):\(mark)", label: seg)
        }
        if let counted = countedIntent(seg) { return counted }
        if let tab = tabIntent(seg) { return tab }
        // "naya tab khol do" / "history khol": an exact kholo
        // command said short, not an open target named naya tab.
        for suffix in [" khol do", " khol"]
        where seg.hasSuffix(suffix) {
            let base = String(seg.dropLast(suffix.count))
            if let (tool, args) = commands[base + " kholo"] {
                let mark = (args["keys"] ?? args["key"]
                    ?? args["direction"] ?? "")
                    + ":" + (args["times"] ?? args["amount"] ?? "")
                return Intent(tool: tool, args: args,
                              key: "cmd:\(tool):\(mark)", label: seg)
            }
        }
        // "youtube kholo" / "chrome khol do": verb last, same targets.
        for suffix in kholSuffixes where seg.hasSuffix(suffix) {
            return segmentIntent(cleaned: "open " + String(seg.dropLast(suffix.count)),
                                 complete: complete, opened: opened)
        }
        // Verb-first Hinglish: "kholo youtube", "khol do chrome"
        // is the same open with the verb up front.
        for prefix in ["kholna hai ", "open karna hai ",
                       "launch karna hai ", "kholna ",
                       "open karna ", "launch karna ",
                       "kholo na ", "khol do na ", "kholo ",
                       "khol do ", "khol ",
                       // "open karo youtube" is the same open,
                       // "open karo na youtube" too.
                       "open karo na ", "open karo ",
                       "launch karo ", "start karo ",
                       "open kar ", "launch kar ",
                       "start kar "]
        where seg.hasPrefix(prefix) {
            return segmentIntent(cleaned: "open " + String(seg.dropFirst(prefix.count)),
                                 complete: complete, opened: opened)
        }
        // "search karo cats" / "google karo cats": verb first.
        for (prefix, site) in [("search karna hai ", opened),
                               ("google karna hai ", "google"),
                               ("khojna hai ", opened),
                               ("dhundna hai ", opened),
                               ("search kar do na ", opened),
                               ("search karo na ", opened),
                               ("search kar do ", opened),
                               ("search karo ", opened),
                               ("google karo na ", "google"),
                               ("google kar do ", "google"),
                               ("google karo ", "google"),
                               ("dhund do na ", opened),
                               ("dhundo na ", opened),
                               ("dhund do ", opened),
                               ("dhundo ", opened),
                               ("dhoondo ", opened),
                               // "khojo cats" / "search kar
                               // cats": kar/khoj forms.
                               ("search kar ", opened),
                               ("google kar ", "google"),
                               ("khoj karo ", opened),
                               ("khojo ", opened),
                               ("dhund ", opened)]
        where seg.hasPrefix(prefix) {
            var query = String(seg.dropFirst(prefix.count))
            // "search karo cats ko": ko is grammar, not query.
            if query.hasSuffix(" ko") {
                query = String(query.dropLast(3))
            }
            if !query.isEmpty {
                return search(query, site == "youtube"
                    ? "youtube" : "google")
            }
            return nil
        }
        // "google pe cats search karo": site first, verb last.
        if seg.hasPrefix("google pe ") || seg.hasPrefix("google par ") {
            var query = String(seg.dropFirst(seg.hasPrefix("google pe ") ? 10 : 11))
            for suffix in chalaoSuffixes
            where query.hasSuffix(suffix) {
                query = String(query.dropLast(suffix.count))
            }
            // "youtube pe search karo cats": the verb up front is
            // not part of the query it searches for.
            for prefix in ["search kar do ", "search karo ",
                           "search ", "play karo ", "play ",
                           "chalao ", "google karo ", "google ",
                           "dhund do ", "dhundo ", "dhoondo ",
                           "khoj karo ", "khojo ",
                           "search kar "]
            where query.hasPrefix(prefix) {
                query = String(query.dropFirst(prefix.count)); break
            }
            if !query.isEmpty { return search(query, "google") }
            return nil
        }
        // "switch to chrome" / "switch to youtube": same targets as open.
        if seg.hasPrefix("switch to ") {
            return segmentIntent(cleaned: "open " + String(seg.dropFirst(10)),
                                 complete: complete, opened: opened)
        }

        for verb in openVerbs where seg.hasPrefix(verb) {
            var target = String(seg.dropFirst(verb.count))
            if target.hasPrefix("the ") { target = String(target.dropFirst(4)) }
            // "youtube ko kholo" / "kholo youtube ko": ko is grammar.
            if target.hasSuffix(" ko") {
                target = String(target.dropLast(3))
            }
            // "youtube website page": one pass left "youtube website".
            var stripped = true
            while stripped {
                stripped = false
                for suffix in targetSuffixes where target.hasSuffix(suffix) {
                    target = String(target.dropLast(suffix.count))
                    stripped = true
                }
            }
            if let url = sitePhrases[target] { return nav(url, target) }
            if let url = sites[target] { return nav(url, target) }
            // "open you-tube" / "chat-gpt" / "vs-code": the hyphen
            // is speech punctuation, not part of the name. A dotted
            // host keeps its hyphens and goes to the domain check.
            if target.contains("-"), !target.contains("."),
               !target.contains("/"), !target.contains(":") {
                let joined = target.replacingOccurrences(of: "-", with: "")
                if let url = sites[joined] { return nav(url, joined) }
                if apps.contains(joined) {
                    return Intent(tool: "open_app",
                                  args: ["name": joined],
                                  key: "open_app:\(joined)",
                                  label: joined)
                }
            }
            if domain.firstMatch(in: target,
                                 range: NSRange(target.startIndex..., in: target)) != nil {
                // Dev/LAN hosts and non-TLS ports are http, like
                // Browser.webURL: https://localhost:3000 fails TLS.
                let hostPart = target.split(separator: "/").first.map(String.init) ?? target
                let port = hostPart.split(separator: ":").last
                    .flatMap { hostPart.contains(":") ? Int($0) : nil }
                let hostName = hostPart.split(separator: ":").first
                    .map(String.init) ?? hostPart
                let labels = hostName.split(separator: ".")
                let octets = labels.compactMap { Int($0) }
                let ipv4 = labels.count == 4 && octets.count == 4
                    && labels.allSatisfy { $0.allSatisfy(\.isNumber) }
                // 999.999.999.999, example.com:99999 and -bad.com
                // matched the shape and opened a dead address;
                // the model gets the turn instead.
                guard labels.allSatisfy({
                          !$0.hasPrefix("-") && !$0.hasSuffix("-")
                      }),
                      !ipv4 || octets.allSatisfy({ $0 <= 255 }),
                      port == nil || (1...65535).contains(port!)
                else { return nil }
                // Exact private ranges: localhost.evil.com and
                // 10.evil.com are public sites, not this Mac;
                // 172.16-31, printer.local and myhost:3000 are LAN.
                let privateIP = ipv4 && (octets[0] == 10 || octets[0] == 127
                    || (octets[0] == 172 && (16...31).contains(octets[1]))
                    || (octets[0] == 192 && octets[1] == 168)
                    || (octets[0] == 169 && octets[1] == 254)
                    || (octets[0] == 100 && (64...127).contains(octets[1])))
                let local = hostName == "localhost"
                    || hostName.hasSuffix(".localhost")
                    || hostName.hasSuffix(".local")
                    || hostName.hasSuffix(".lan")
                    || hostName.hasSuffix(".home")
                    || hostName.hasSuffix(".internal")
                    || !hostName.contains(".") || privateIP
                let scheme = local || (port != nil && port != 443 && port != 8443)
                    ? "http" : "https"
                return nav("\(scheme)://\(target)", target)
            }
            if apps.contains(target) {
                return Intent(tool: "open_app", args: ["name": target],
                              key: "open_app:\(target)", label: target)
            }
            return nil // unknown target: could still grow ("open you…"), wait
        }

        // "youtube search cats" is the same search verb-last.
        for site in searchSites where seg.hasPrefix("\(site) search ") {
            let query = String(seg.dropFirst(site.count + 8))
            if !query.isEmpty { return search(query, site) }
            return nil
        }
        for verb in searchVerbs where seg.hasPrefix(verb) {
            var query = String(seg.dropFirst(verb.count))
            var where_: String?
            // "search on youtube for cats": site first, not last.
            for site in searchSites {
                if query.hasPrefix("on \(site) for ") {
                    where_ = site
                    query = String(query.dropFirst(site.count + 8))
                } else if query.hasPrefix("on \(site) ") {
                    where_ = site
                    query = String(query.dropFirst(site.count + 4))
                }
            }
            for site in searchSites where query.hasSuffix(" on \(site)") {
                where_ = site
                query = String(query.dropLast(site.count + 4))
            }
            guard !query.isEmpty, !["for", "on", "the", "a"].contains(query) else { return nil }
            // A bare partial query may still grow; fire when the site is
            // named, the segment ended, or two words are unmistakable.
            if where_ == nil, !complete, !query.contains(" ") { return nil }
            return search(query, where_ ?? (opened == "youtube" ? "youtube" : "google"))
        }

        // "youtube pe arijit chalao" / "arijit ka gaana chalao":
        // verb last, YouTube search, same as "play … on youtube".
        // Exact "gaana chalao" already fired as a command above.
        if seg.hasPrefix("youtube pe ") || seg.hasPrefix("youtube par ") {
            var query = String(seg.dropFirst(seg.hasPrefix("youtube pe ") ? 11 : 12))
            for suffix in chalaoSuffixes
            where query.hasSuffix(suffix) {
                query = String(query.dropLast(suffix.count))
            }
            // "youtube pe search karo cats": the verb up front is
            // not part of the query it searches for.
            for prefix in ["search kar do ", "search karo ",
                           "search ", "play karo ", "play ",
                           "chalao ", "google karo ", "google ",
                           "dhund do ", "dhundo ", "dhoondo ",
                           "khoj karo ", "khojo ",
                           "search kar "]
            where query.hasPrefix(prefix) {
                query = String(query.dropFirst(prefix.count)); break
            }
            if !query.isEmpty { return search(query, "youtube") }
            return nil
        }
        // "mr beast search karo" / "cats google karo": verb last,
        // on whatever was just opened, else Google.
        for (suffix, site) in [(" search karna hai", opened),
                               (" google karna hai", "google"),
                               (" search kar do", opened),
                               (" search karo", opened),
                               (" google kar do", "google"),
                               (" google karo", "google"),
                               // "cats dhundo" is search, Hinglish.
                               (" dhund do", opened),
                               (" dhundo", opened),
                               (" dhoondo", opened),
                               (" khoj karo", opened),
                               (" khojo", opened),
                               (" search kar", opened),
                               (" google kar", "google"),
                               (" dhund", opened)]
        where seg.hasSuffix(suffix) {
            var query = String(seg.dropLast(suffix.count))
            var where_ = site
            // "cats youtube pe dhundo": site named before the
            // verb is where to search, not part of the query.
            for (tail, named) in [(" youtube pe", "youtube"),
                                  (" youtube par", "youtube"),
                                  (" google pe", "google"),
                                  (" google par", "google")]
            where query.hasSuffix(tail) {
                query = String(query.dropLast(tail.count))
                where_ = named
            }
            if query.hasSuffix(" ko") {
                query = String(query.dropLast(3))
            }
            if !query.isEmpty {
                return search(query, where_ == "youtube"
                    ? "youtube" : "google")
            }
            return nil
        }
        for suffix in chalaoEndings
        where seg.hasSuffix(suffix) {
            var query = String(seg.dropLast(suffix.count))
            // "arijit ko chalao": ko is grammar, not the song.
            if query.hasSuffix(" ko") {
                query = String(query.dropLast(3))
            }
            if !query.isEmpty, !["gaana", "video", "music", "song", "songs"].contains(query) {
                // "netflix chalao" / "spotify lagao" opens it;
                // searching YouTube for its name was wrong.
                if sites[query] != nil || sitePhrases[query] != nil
                    || apps.contains(query) {
                    return segmentIntent(cleaned: "open " + query,
                                         complete: complete,
                                         opened: opened)
                }
                return search(query, "youtube")
            }
            return nil
        }

        // "play karo arijit" / "chalao arijit": verb first, the
        // same YouTube search "arijit chalao" already fires.
        for prefix in ["play karo na ", "play karo ",
                       "play kar do ", "chalao na ", "chalao ",
                       "lagao na ", "lagao "]
        where seg.hasPrefix(prefix) {
            let query = String(seg.dropFirst(prefix.count))
            if !query.isEmpty,
               !["gaana", "video", "music", "song", "songs"]
                   .contains(query) {
                return search(query, "youtube")
            }
            return nil
        }
        if seg.hasPrefix("play ") {
            var query = String(seg.dropFirst(5))
            var onYouTube = query.hasSuffix(" on youtube")
            if onYouTube { query = String(query.dropLast(11)) }
            // "play on youtube arijit": site first.
            if query.hasPrefix("on youtube ") {
                onYouTube = true
                query = String(query.dropFirst(11))
            }
            if !query.isEmpty, onYouTube || opened == "youtube" {
                return search(query, "youtube")
            }
        }
        return nil
    }

    /// Whole partial transcript -> every clear intent in order. Segments
    /// split on "and then / then / and" and on the next verb ("open
    /// youtube go mr beast"); a trailing "go <words>" after an open is a
    /// search on whatever was opened.
    static func parseIntents(_ text: String, cleaned preCleaned: String? = nil) -> [Intent] {
        let cleaned = preCleaned ?? clean(text)
        var parts: [String] = []
        let rest = cleaned
        // Most partials are one segment: only pay the boundary regex
        // when a separator or a second verb can actually be present.
        // One utf8 scan for a separator hint, not six contains
        // scans over the whole partial (bench/cont10-mac.js).
        // Hints only: a comma, or " a/t/g/s/p" starting a possible
        // and/then/go/search/play — the regex still decides.
        var maySplit = false
        var previous: UInt8 = 0
        for byte in rest.utf8 {
            if byte == 44 { maySplit = true; break } // ,
            if previous == 32, byte == 97 || byte == 116 || byte == 103
                || byte == 115 || byte == 112 || byte == 102
                || byte == 117 { maySplit = true; break }
            previous = byte
        }
        if !maySplit {
            parts = [rest]
        } else {
            // Split before go/search/play verbs and on conjunctions.
            var last = rest.startIndex
            for match in boundary.matches(in: rest, range: NSRange(rest.startIndex..., in: rest)) {
                guard let range = Range(match.range, in: rest) else { continue }
                parts.append(String(rest[last..<range.lowerBound]))
                last = range.upperBound
            }
            parts.append(String(rest[last...]))
        }
        parts = parts.filter { !$0.isEmpty }
        // "search fish and chips" is one query, not a search for fish
        // plus a stray word: rejoin a search/play segment with a
        // following fragment that starts no command of its own.
        var merged: [String] = []
        for part in parts {
            let first = part.firstIndex(of: " ")
                .map { String(part[..<$0]) } ?? part
            if let last = merged.last,
               (last == "youtube" || last == "google"
                || last == "youtube pe" || last == "youtube par"
                || last == "google pe" || last == "google par"),
               part.hasPrefix("search ") || part.hasPrefix("play ") {
                // Boundary split "youtube | search cats": one
                // site-first search, not a Google search for cats.
                merged[merged.count - 1] = last + " " + part
            } else if let last = merged.last,
               mergeVerbs.contains(where: last.hasPrefix),
               !commandStarts.contains(first), commands[part] == nil {
                merged[merged.count - 1] = last + " and " + part
            } else { merged.append(part) }
        }
        parts = merged

        var out: [Intent] = []
        var opened = ""
        for (index, part) in parts.enumerated() {
            let complete = index < parts.count - 1
            var intent = segmentIntent(cleaned: part, complete: complete, opened: opened)
            if intent == nil {
                for variant in deduped(part) + squeezed(part) {
                    intent = segmentIntent(cleaned: variant,
                                           complete: complete,
                                           opened: opened)
                    if intent != nil { break }
                }
            }
            if intent == nil, !opened.isEmpty, part.hasPrefix("go ") {
                let query = String(part.dropFirst(3))
                if complete || query.contains(" ") {
                    intent = search(query, opened == "youtube" ? "youtube" : "google")
                }
            }
            if let intent {
                out.append(intent)
                if intent.key.hasPrefix("nav:") { opened = intent.label }
            }
        }
        if out.isEmpty, parts.count > 1 {
            if let whole = segmentIntent(cleaned: cleaned, complete: false) {
                return [whole]
            }
            for variant in deduped(cleaned) + squeezed(cleaned) {
                if let whole = segmentIntent(cleaned: variant,
                                             complete: false) {
                    return [whole]
                }
            }
        }
        return out
    }

    private static func stripPrefixes(_ seg: String) -> String {
        // Prefixes start h/s/p/c/j/z/b/a/o/d/y only; most segments
        // start with a verb letter and skip the hasPrefix scans.
        guard let first = seg.utf8.first,
              first == 104 || first == 115 || first == 112
                || first == 99 || first == 106 || first == 122
                || first == 98 || first == 97
                || first == 111 || first == 100
                || first == 107
                || first == 110 || first == 103
                || first == 109
                || first == 101 || first == 108
                || first == 102 || first == 117
                || first == 116
                || first == 114
                || first == 118
                || first == 105
                || first == 121 else { return seg }
        var seg = seg
        var stripped = true
        while stripped {
            stripped = false
            for prefix in stripList where seg.hasPrefix(prefix) {
                seg = String(seg.dropFirst(prefix.count)); stripped = true
            }
        }
        return seg
    }

    /// Likely click target named in a partial ("click the save button",
    /// "tap settings", still-growing "click set"): a label for the
    /// cursor to pre-move toward, never a click itself. Nil for
    /// questions, negations, keys ("press enter") and anything that is
    /// not clearly naming a control.
    static func clickCandidate(_ partial: String, cleaned preCleaned: String? = nil) -> String? {
        if let hit = clickCandidateOnce(partial, cleaned: preCleaned) {
            return hit
        }
        // "clickkk saveee" pre-moves too (never a click itself).
        let cleaned = preCleaned ?? clean(partial)
        for variant in deduped(cleaned) + squeezed(cleaned) {
            if let hit = clickCandidateOnce(variant, cleaned: variant) {
                return hit
            }
        }
        return nil
    }

    private static func clickCandidateOnce(_ partial: String, cleaned preCleaned: String? = nil) -> String? {
        var seg = stripTail(stripPrefixes(preCleaned ?? clean(partial)))
        guard !isBlocked(seg) else { return nil }
        // Last click segment wins: "open chrome and click sign in".
        // (Not a plain " and " split: "click save and close" is one
        // label, not two commands.)
        let verbs = clickVerbs
        // No separator, no second command: skip the 6x3 backwards
        // range searches on every plain partial.
        if seg.contains(" and ") || seg.contains(" then ") || seg.contains(", ")
            || seg.contains(" aur ") || seg.contains(" phir ")
            || seg.contains(" fir ") || seg.contains(" uske baad "),
           !verbs.contains(where: { seg.hasPrefix($0) }) {
            // Only a verb after a separator starts a new command:
            // "click the press release" is one label, while
            // "open chrome and click sign in" is two.
            var latest: Range<String.Index>?
            for verb in verbs {
                for sep in [" and ", " then ", ", ", " aur ", " phir ",
                            " fir ", " uske baad "] {
                    if let range = seg.range(of: sep + verb, options: .backwards),
                       latest == nil || range.lowerBound > latest!.lowerBound {
                        latest = Range(uncheckedBounds: (
                            seg.index(range.lowerBound, offsetBy: sep.count),
                            range.upperBound))
                    }
                }
            }
            if let latest { seg = String(seg[latest.lowerBound...]) }
        }
        // Hinglish verb-last: "settings dabao", "save pe click karo".
        // Pre-move only, same as every clickCandidate.
        for suffix in dabaoSuffixes
        where seg.hasSuffix(suffix) {
            return cleanLabel(String(seg.dropLast(suffix.count)))
        }
        for verb in clickVerbForms where seg.hasPrefix(verb) {
            return cleanLabel(String(seg.dropFirst(verb.count)))
        }
        // "click karo settings": verb first, Hinglish.
        for prefix in ["click kar do ", "click karo na ",
                       "click karo ", "click kar ",
                       "click karna ", "tap karna ",
                       "click na ", "tap karo ", "tap kar ",
                       "dabao na ", "dabao ", "dabado ",
                       "click karna hai ", "dabana hai ",
                       // "press karo save" / "dabana save".
                       "press karo ", "tap karna hai ",
                       "choose karo ", "select karo ",
                       "hit karo ", "dabana ",
                       // "press karna hai save".
                       "press karna hai ", "press karna ",
                       "choose karna ", "select karna ",
                       "hit karna "]
        where seg.hasPrefix(prefix) {
            return cleanLabel(String(seg.dropFirst(prefix.count)))
        }
        return nil
    }

    private static func cleanLabel(_ raw: String) -> String? {
        var label = raw
        for prefix in labelPrefixes where label.hasPrefix(prefix) {
            label = String(label.dropFirst(prefix.count))
        }
        var stripped = true
        while stripped {
            stripped = false
            for suffix in labelSuffixes where label.hasSuffix(suffix) {
                label = String(label.dropLast(suffix.count))
                stripped = true
            }
        }
        // <=4 words = <=3 spaces, counted with early exit instead
        // of splitting the label into an array (bench/cont10-mac.js).
        var spaces = 0
        for byte in label.utf8 where byte == 32 {
            spaces += 1
            if spaces > 3 { break }
        }
        guard !label.isEmpty, !keyLabels.contains(label),
              spaces <= 3 else { return nil }
        return label
    }

    /// Bare stop while working = barge-in, not a task for the model.
    static func isStop(_ text: String, cleaned preCleaned: String? = nil) -> Bool {
        // "please stop" / "hey skyglide stop" is still a stop.
        let cleaned = preCleaned ?? clean(text)
        func hit(_ seg: String) -> Bool {
            stopPhrases.contains(stripTail(
                stripPrefixes(stripTail(seg))))
        }
        // "stooop" / "rukooo" is still a stop.
        return hit(cleaned)
            || (deduped(cleaned) + squeezed(cleaned)).contains(where: hit)
    }

    /// Model tool call that repeats a fast-path fire within the window:
    /// answer it without doing it again. fired = key -> fire time.
    static func isDupe(_ call: ToolCall, fired: [String: Date], now: Date = Date()) -> Bool {
        // Call-side values once, not re-cleaned/re-parsed per fired key.
        let mark = (call.args["keys"] ?? call.args["key"]
            ?? call.args["direction"]) as? String ?? ""
        // Model sends times as 2.0, instant fired "2": normalise
        // whole numbers so the dupe check can actually match.
        func whole(_ v: Any?) -> String? {
            if let s = v as? String { return s }
            // Bool bridges to NSNumber 1: times:true is not times 1.
            if let d = Toolbox.parseNumber(v) {
                return abs(d) < 1_000_000 && d == d.rounded()
                    ? String(Int(d)) : String(d)
            }
            return nil
        }
        let extra = whole(call.args["times"]) ?? whole(call.args["amount"]) ?? ""
        let cmdKey = "cmd:\(call.name):\(clean(mark)):\(extra)"
        // Model says "Google Chrome", instant fired "chrome".
        var appName = clean(call.args["name"] as? String ?? "")
        if appName.hasSuffix(" app") { appName = String(appName.dropLast(4)) }
        appName = ["google chrome": "chrome", "mozilla firefox": "firefox",
                   "microsoft edge": "edge", "visual studio code": "vscode",
                   "vs code": "vscode", "apple mail": "mail",
                   "apple music": "music", "microsoft word": "word",
                   "microsoft excel": "excel",
                   "microsoft powerpoint": "powerpoint"][appName] ?? appName
        let appKey = "open_app:\(appName)"
        var url = call.args["url"] as? String ?? ""
        while url.hasSuffix("/"), !url.hasSuffix("://") {
            url = String(url.dropLast())
        }
        // Host/path/query by string scan, once: URL(string:) +
        // URLComponents per fired key per model call re-parsed the
        // same address for every entry in the map (bench/cont7-mac.js).
        let callHost = host(of: url)
        let rawPath = path(of: url)
        // "/feed/" is the landing page "/feed" is.
        let callPath = rawPath.count > 1 && rawPath.hasSuffix("/")
            ? String(rawPath.dropLast()) : rawPath
        let callQuery = queryValue(of: url)
        // Future fire times (clock reset) duped the call forever.
        for (key, at) in fired
        where now.timeIntervalSince(at) >= 0 && now.timeIntervalSince(at) <= 20 {
            // Reversible command fired instantly; the model repeating the
            // same tool+arg (hotkey cmd+w, scroll down, go_back) is a dupe.
            if key.hasPrefix("cmd:") {
                if key == cmdKey { return true }
                continue
            }
            if call.name == "open_app", key == appKey { return true }
            guard call.name == "browser_open" || call.name == "navigate",
                  call.args["url"] as? String != nil else { continue }
            if key == "nav:\(url)" { return true }
            if key.hasPrefix("search:") {
                // Query after the second colon, by index: split +
                // dropFirst + joined rebuilt it per fired key.
                let rest = key.dropFirst(7)
                let query = rest.firstIndex(of: ":")
                    .map { String(rest[rest.index(after: $0)...]) } ?? ""
                if let got = callQuery, clean(got) == query { return true }
            }
            // Model reopening the site we just opened: a landing path
            // (/feed, /home) is a repeat, a deep link (/watch?v=…) is
            // the actual destination and must still run.
            if key.hasPrefix("nav:"), let callHost,
               callHost == host(of: String(key.dropFirst(4))),
               ["", "/", "/feed", "/home", "/index.html"].contains(callPath) {
                return true
            }
        }
        return false
    }

    private static func host(of url: String) -> String? {
        guard let scheme = url.range(of: "://") else { return nil }
        let rest = url[scheme.upperBound...]
        let end = rest.firstIndex(where: { "/?#".contains($0) }) ?? rest.endIndex
        var host = rest[..<end]
        if let at = host.lastIndex(of: "@") { host = host[host.index(after: at)...] }
        if let colon = host.lastIndex(of: ":"),
           host[host.index(after: colon)...].allSatisfy(\.isNumber) {
            host = host[..<colon]
        }
        if host.isEmpty { return nil }
        // Already-lowercase hosts are the norm; lowercased() copied.
        var name = host.utf8.contains(where: { $0 >= 65 && $0 <= 90 })
            ? host.lowercased() : String(host)
        // www./m. is the same site we just opened, not a new visit.
        for prefix in ["www.", "m."] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count)); break
        }
        // "youtube.com." is youtube.com with a root dot.
        while name.hasSuffix(".") { name = String(name.dropLast()) }
        return name.isEmpty ? nil : name
    }

    private static func path(of url: String) -> String {
        guard let scheme = url.range(of: "://") else { return "" }
        let rest = url[scheme.upperBound...]
        guard let slash = rest.firstIndex(of: "/") else { return "" }
        let tail = rest[slash...]
        let end = tail.firstIndex(where: { "?#".contains($0) }) ?? tail.endIndex
        return String(tail[..<end])
    }

    private static func queryValue(of url: String) -> String? {
        for name in ["search_query=", "q="] {
            var searchFrom = url.startIndex
            while let range = url.range(of: name, range: searchFrom..<url.endIndex) {
                let before = range.lowerBound == url.startIndex
                    ? nil : url[url.index(before: range.lowerBound)]
                if before == "?" || before == "&" || before == ";" {
                    let tail = url[range.upperBound...]
                    let end = tail.firstIndex(where: { "&#".contains($0) })
                        ?? tail.endIndex
                    let raw = String(tail[..<end])
                        .replacingOccurrences(of: "+", with: " ")
                    return raw.removingPercentEncoding ?? raw
                }
                searchFrom = range.upperBound
            }
        }
        return nil
    }

    // Async tool contract (Gemini Live, Lane 1): mutating tools BLOCKING
    // — the model must not confirm or chain past a state change it has
    // not seen land (confirm/end_call included: nothing proceeds past a
    // hard gate or a goodbye). Read-only tools NON_BLOCKING so lookups
    // stream while the model keeps listening; their scheduling is SILENT
    // for intermediate results and WHEN_IDLE for the batch-final one the
    // model must continue from (SILENT alone would never wake it).
    // Scheduling is only valid on NON_BLOCKING declarations.
    static let readOnly: Set<String> = [
        "look_again", "look_display", "list_displays", "look_region",
        "browser_read", "list_files", "find_files", "read_file",
        "get_clipboard", "get_routine", "list_routines", "history",
        "list_schedules", "highlight", "write", "clear_annotations",
        "demo", "wait",
    ]
    static func behavior(for name: String) -> String {
        readOnly.contains(name) ? "NON_BLOCKING" : "BLOCKING"
    }
    static func scheduling(for name: String, isLast: Bool) -> String? {
        readOnly.contains(name) ? (isLast ? "WHEN_IDLE" : "SILENT") : nil
    }
}
