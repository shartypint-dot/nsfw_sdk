"""Seeds packages/nsfw_sdk_core/data from LDNOOBW (CC-BY-4.0).

Run once:  python3 -I tools/import_ldnoobw.py <path to LDNOOBW clone> packages/nsfw_sdk_core/data
It overwrites the seeded category files, so re-apply hand edits afterwards.

The category split below was made by hand and has NOT been reviewed by native
speakers. Entries that are ordinary, medical or identity words are dropped.
"""
import pathlib, re, sys

src, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
COMMIT = "5faf2ba42d7b1c0977169ec3611df25a3c08eb13"

# Anything referring to young people is never imported into a sexual list.
MINOR_STEMS = ("child", "kid", "girl", "boy", "teen", "school", "young", "pedo",
               "paedo", "lol", "jail", "shota", "barely")

def cat(text):
    return {t.strip() for t in text.split("|") if t.strip()}

# For each language: the default category, then the exceptions.
RULES = {
 "en": ("sexualExplicit", {
  "drop": cat("sex|sexo|sexual|sexually|sexuality|anus|penis|vagina|vulva|clitoris|nipple|nipples|genitals|semen|intercourse|ejaculation|orgasm|masturbate|masturbating|masturbation|rectum|fecal|incest|sodomy|rape|raping|rapist|date rape|daterape|nude|nudity|topless|big breasts|butt|tit|scat|escort|domination|snatch|swinger|suck|sucks|how to kill|how to murder|viagra|cialis|swastika|neonazi|negro|xx|strap on|tied up|big black|tight white|tongue in a|taste my|make me come|jelly donut|cornhole|santorum|shrimping|scissoring|snowballing|skeet|fingering|eunuch|nambla|undressing"),
  "profanity": cat("apeshit|arsehole|ass|asshole|assmunch|bastard|bastardo|bitch|bitches|bollocks|bullshit|clusterfuck|cock|cocks|dick|fuck|fuckin|fucking|fucktards|god damn|motherfucker|piece of shit|pissing|shit|shitblimp|shitty|tosser|twat|wank|dingleberry|dingleberries|poof"),
  "harassment": cat("beaner|beaners|bimbos|bulldyke|carpet muncher|carpetmuncher|coon|coons|darkie|fag|faggot|fudge packer|fudgepacker|honkey|jigaboo|jiggaboo|jiggerboo|kike|mong|nig nog|nigga|nigger|paki|pikey|raghead|shemale|slanteye|slut|spastic|spic|towelhead|tranny|wetback|white power|whore"),
  "sexualSuggestive": cat("sexy|erotic|erotism|horny|boob|boobs|tits|titties|titty|busty|panties|panty|kinky|playboy|hooker|bondage|grope|humping|lovemaking|golden shower|strip club|pleasure chest|hot chick"),
 }),
 "es": ("sexualExplicit", {
  "drop": cat("Asesinato|asno|Caca|concha|Drogas|Esperma|Heroína|infierno|martillo|Nazi|Orina|Pedo|Pis|Pezón|Racista|Sádico|Semen|Sexo|Travesti|Trio|Vulva|Prostituta"),
  "profanity": cat("bastardo|Cabrón|Gilipichis|Mierda|Pinche|maldito|vete a la mierda|Coño"),
  "harassment": cat("Bollera|Gilipollas|Hija de puta|Hijaputa|Hijo de puta|Hijoputa|Idiota|Imbécil|Jilipollas|Kapullo|Lameculos|Marica|Maricón|Mariconazo|Pendejo|Pervertido|Ramera|Puta|Soplagaitas|Soplapollas"),
  "sexualSuggestive": cat("Maciza|Macizorra|Tía buena"),
 }),
 "fr": ("profanity", {
  "drop": cat("bite|bitte|con|conne|chatte|folle|gerbe|gerber|meuf|tanche|trique|pédale|ramoner|bander|gueule|péter|pipi|caca|MALPT|grande folle|suce|baiser"),
  "sexualExplicit": cat("branlage|branler|branlette|brouter le cresson|clito|clitoris|couilles|cramouille|enculé|enculée|enculeur|enculeurs|foutre|jouir|palucher|sac à foutre|teuch|tringler|troncher|turlute|zigounette|zizi|ménage à trois"),
  "harassment": cat("branleur|branleuse|connard|connasse|enfoiré|enfoirée|fille de pute|fils de pute|gouine|grogniasse|la putain de ta mère|nègre|negro|nique ta mère|nique ta race|pédé|pouffiasse|pute|salaud|salope|tapette"),
 }),
 "pt": ("profanity", {
  "drop": cat("aborto|amador|ânus|aranha|ariano|bissexual|boob|bumbum|burro|camisinha|cerveja|clitoris|cocaína|coito|comer|cona|consolo|cu|fecal|heroína|heterosexual|homem gay|homoerótico|homosexual|inferno|lésbica|lolita|mama|pau|passar um cheque|pênis|pinto|saco|torneira|veado|dum raio|frango assado"),
  "sexualExplicit": cat("boceta|chochota|chupar|foder|gozar|grelho|punheta|queca|transar|vibrador|xana|xochota|dar o rabo"),
  "harassment": cat("bicha|biscate|corno|filho da puta|paneleiro|puta que te pariu|vadia"),
 }),
 "ru": ("profanity", {
  "drop": cat("byk|gol|petuh|uboy|styervo|мент|фига|секс|голый|обнаженный|какая разница|другой дразнится|хрен|бугор|хапать|ты мне ваньку не валяй|половое сношение|как два пальца обоссать"),
  "sexualExplicit": cat("дрочить|ебать|играть на кожаной флейте|траxать|сиськи|встать раком|trakhat'sya|pososi moyu konfetku|otsosi"),
  "harassment": cat("pedik|pidar gnoinyj|sukin syn|гандон|говнюк|жополиз|мудило|мудозвон|хохол|мандавошка"),
 }),
 "zh": ("profanity", {
  "drop": cat("13.|13点|九游|乳房|成人|处女|月经|激情|私服|刚度|老二|老味|老母|祖宗|精子|肥西|玉杵|花柳|迷药|包皮|外阴|阴道|阴部|阴茎|阴毛|靠背|靠腰|靠北|靠母|靠爸|硬膠|你老闆|你老母|笨實|粉腸|性无能|性器|阳萎|小肉粒|肉壁|瓜娃子|娘的"),
  "sexualExplicit": cat("三级片|乳交|乳波臀浪|交配|做爱|卖淫|口交|叫床|吹箫|巨乳|性交|性爱|情色|打炮|打飞机|抽插|招妓|淫乱|淫妇|淫水|淫秽|淫荡|肛交|色情|浪叫|扒光|射精|射你|强奸|轮奸|鸡奸|插你|插死你|想上你|湿透的内裤|屄|肏|屌|阳具|阴唇|阴户|阴核|龟头|陰莖"),
  "harassment": cat("傻比|傻逼|婊子|婊子养的|贱人|贱货|王八蛋|杂种|白痴|白癡|笨蛋|荡妇|烂货|龟儿子"),
 }),
 "ar": ("sexualExplicit", {
  "drop": cat("مص|تمص|لعق|لحس|فرج|شاذ|ثدي|قضيب|جماع|اغتصاب|خنثي|احتلام|شرج|بظر|حلمة|بيضان|مبادل|شهوة|لبوة"),
  "harassment": cat("لوطي|عاهرة|شرموطة|قحبة|خول|عرص|متناك|متناكة"),
 }),
 "hi": ("profanity", {
  "drop": cat("maal|pataka|patakha|kutta|saala|suar|najayaz"),
  "sexualExplicit": cat("boobe|chod|chodu|chodu bhagat|chooche|choochi|choope|choot|choot ke baal|chuche|chuchi|chudaap|chudai khanaa|chudam chudai|chude|chut|chut ke baal|chut maarli|loda|lodu|lund|lund choos|mooh mein le|mutth|maa ki chut|teri maa ki chut|tu chuda"),
  "harassment": cat("bhangi|chinki|chakke|hijda|hijra|paki|randi|raand|randaap|randi rona|saali randi|kamine|kaminey|kanjar|kutta kamina|kutte ki aulad|kutte ki jat|kuttiya|suar ki aulad|chutia|chutiya|chootia|chootiya|gandu|behen chod|beti chod|madar chod|madarchod|madhavchod|najayaz aulaad|najayaz paidaish|bhadva|bhadve|bhandve|chinaal|gashti|gasti|ghasti|saala kutta|saali kutti"),
  "sexualSuggestive": cat("hawas|hawas ke pujari|tharak|tharki"),
 }),
}
# LDNOOBW's "hi" list is written in Latin letters.
OUTPUT_NAME = {"hi": "hi-Latn"}

# Small additions that are not from LDNOOBW.
EXTRA = {("en", "sexualSuggestive"): ["have sex", "having sex", "sex with", "sex video", "sex videos", "sex chat", "nudes"],
         ("en", "sexualExplicit"): ["fuck me", "fuck her", "fuck him", "fuck a"],
         ("en", "harassment"): ["kill yourself", "rape you", "rape her"]}

for lang, (default, rules) in RULES.items():
    buckets = {}
    for raw in (src / lang).read_text(encoding="utf-8").splitlines():
        term = raw.strip()
        if not term or term in rules.get("drop", ()):
            continue
        low = term.lower()
        if any(s in low for s in MINOR_STEMS):
            continue
        # Unreadable acronyms are left out.
        if re.fullmatch(r"[b-df-hj-np-tv-z]{4,}", low) and low != "bdsm":
            continue
        # Single Chinese characters are mostly ordinary words.
        if lang == "zh" and len(term) == 1 and term not in "屄肏屌":
            continue
        category = next((c for c, s in rules.items() if c != "drop" and term in s), default)
        buckets.setdefault(category, []).append(term)
    name = OUTPUT_NAME.get(lang, lang)
    (out / name).mkdir(parents=True, exist_ok=True)
    for (l, c), terms in EXTRA.items():
        if l == name:
            buckets.setdefault(c, []).extend(terms)
    for category, terms in buckets.items():
        head = (f"# version: 1\n# Seeded from LDNOOBW ({COMMIT[:12]}), CC-BY-4.0. Modified: filtered and split.\n"
                "# One term per line.\n")
        (out / name / f"{category}.txt").write_text(head + "\n".join(dict.fromkeys(terms)) + "\n", encoding="utf-8")
    print(name, {c: len(t) for c, t in buckets.items()})
