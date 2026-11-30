-- fontconfig.lua
-- A lua library for interfacing with FontConfig
-- Use it to find installed fonts.
-- Note: this is LLM generated slop. It'll need to be rewritten or at least checked over and tested.
--
-- # Usage
-- local fc = require("fontconfig")
-- local fonts = fc.new()
-- local match = fonts:match({ lang = "ja", monospace = true })
-- print(match.file, match.index)

local ffi = require("ffi")

ffi.cdef[[
typedef unsigned char FcChar8;
typedef unsigned int  FcChar32;
typedef int           FcBool;

typedef enum _FcType {
    FcTypeUnknown = -1,
    FcTypeVoid,
    FcTypeInteger,
    FcTypeDouble,
    FcTypeString,
    FcTypeBool,
    FcTypeMatrix,
    FcTypeCharSet,
    FcTypeFTFace,
    FcTypeLangSet,
    FcTypeRange
} FcType;

typedef enum _FcResult {
    FcResultMatch,
    FcResultNoMatch,
    FcResultTypeMismatch,
    FcResultNoId,
    FcResultOutOfMemory
} FcResult;

typedef enum _FcMatchKind {
    FcMatchPattern,
    FcMatchFont,
    FcMatchScan
} FcMatchKind;

typedef struct _FcConfig    FcConfig;
typedef struct _FcPattern   FcPattern;
typedef struct _FcObjectSet FcObjectSet;
typedef struct _FcCharSet   FcCharSet;
typedef struct _FcLangSet   FcLangSet;
typedef struct _FcStrSet    FcStrSet;
typedef struct _FcStrList   FcStrList;

typedef struct _FcFontSet {
    int nfont;
    int sfont;
    FcPattern **fonts;
} FcFontSet;

/* Config & initialization */
FcConfig * FcInitLoadConfigAndFonts(void);
FcBool     FcConfigSubstitute(FcConfig *config, FcPattern *p, FcMatchKind kind);
void       FcDefaultSubstitute(FcPattern *pattern);

/* Patterns */
FcPattern * FcPatternCreate(void);
void        FcPatternDestroy(FcPattern *p);
FcBool      FcPatternAddInteger(FcPattern *p, const char *object, int i);
FcBool      FcPatternAddDouble(FcPattern *p, const char *object, double d);
FcBool      FcPatternAddString(FcPattern *p, const char *object, const FcChar8 *s);
FcBool      FcPatternAddBool(FcPattern *p, const char *object, FcBool b);
FcBool      FcPatternAddCharSet(FcPattern *p, const char *object, const FcCharSet *c);
FcBool      FcPatternAddLangSet(FcPattern *p, const char *object, const FcLangSet *l);

FcResult    FcPatternGetString(const FcPattern *p, const char *object, int n, FcChar8 **s);
FcResult    FcPatternGetInteger(const FcPattern *p, const char *object, int n, int *i);
FcResult    FcPatternGetDouble(const FcPattern *p, const char *object, int n, double *d);
FcResult    FcPatternGetBool(const FcPattern *p, const char *object, int n, FcBool *b);
FcResult    FcPatternGetLangSet(const FcPattern *p, const char *object, int n, FcLangSet **l);

/* Object sets & font sets */
FcObjectSet * FcObjectSetCreate(void);
FcBool        FcObjectSetAdd(FcObjectSet *os, const char *object);
void          FcObjectSetDestroy(FcObjectSet *os);
void          FcFontSetDestroy(FcFontSet *s);

/* Matching & listing */
FcPattern * FcFontMatch(FcConfig *config, FcPattern *p, FcResult *result);
FcFontSet * FcFontList(FcConfig *config, FcPattern *p, FcObjectSet *os);

/* CharSet helpers */
FcCharSet * FcCharSetCreate(void);
void        FcCharSetDestroy(FcCharSet *fcs);
FcBool      FcCharSetAddChar(FcCharSet *fcs, FcChar32 ucs4);

/* LangSet helpers */
FcLangSet * FcLangSetCreate(void);
void        FcLangSetDestroy(FcLangSet *ls);
FcBool      FcLangSetAdd(FcLangSet *ls, const FcChar8 *lang);
FcStrSet  * FcLangSetGetLangs(const FcLangSet *ls);

/* StrSet / StrList helpers */
FcStrList * FcStrListCreate(FcStrSet *set);
FcChar8   * FcStrListNext(FcStrList *list);
void        FcStrListDone(FcStrList *list);
void        FcStrSetDestroy(FcStrSet *set);
]]

local C = ffi.load("fontconfig")

-- Standard FontConfig constant mappings
local WEIGHT = {
    thin = 0, extralight = 40, ultralight = 40, light = 50,
    demilight = 55, semilight = 55, book = 75, regular = 80,
    normal = 80, medium = 100, demibold = 180, semibold = 180,
    bold = 200, extrabold = 205, ultrabold = 205, black = 210,
    heavy = 210,
}

local SLANT = {
    roman = 0,
    italic = 100,
    oblique = 110,
}

local WIDTH = {
    ultracondensed = 50,
    extracondensed = 63,
    condensed = 75,
    semicondensed = 87,
    normal = 100,
    semiexpanded = 113,
    expanded = 125,
    extraexpanded = 150,
    ultraexpanded = 200,
}

local SPACING = {
    proportional = 0,
    dual = 90,
    mono = 100,
    monospace = 100,
    charcell = 110,
}

local DEFAULT_FIELDS = {
    "file",
    "family",
    "style",
    "fullname",
    "postscriptname",
    "weight",
    "slant",
    "width",
    "spacing",
    "scalable",
    "index",
    "lang",
}

local M = {}

local function resolve_enum(val, table_map)
    if val == nil then return nil end
    if type(val) == "number" then return val end
    if type(val) == "string" then
        local mapped = table_map[val:lower()]
        if mapped then return mapped end
    end
    error("Invalid enum value: " .. tostring(val), 3)
end

-- Iterate UTF-8 codepoints from a Lua string
local function utf8_codepoints(str)
    local i, len = 1, #str
    return function()
        if i > len then return nil end
        local b1 = str:byte(i)
        local cp, width
        if b1 < 0x80 then
            cp, width = b1, 1
        elseif b1 >= 0xC2 and b1 <= 0xDF and i + 1 <= len then
            local b2 = str:byte(i + 1)
            cp = (b1 % 0x20) * 64 + (b2 % 0x40)
            width = 2
        elseif b1 >= 0xE0 and b1 <= 0xEF and i + 2 <= len then
            local b2, b3 = str:byte(i + 1), str:byte(i + 2)
            cp = (b1 % 0x10) * 4096 + (b2 % 0x40) * 64 + (b3 % 0x40)
            width = 3
        elseif b1 >= 0xF0 and b1 <= 0xF4 and i + 3 <= len then
            local b2, b3, b4 = str:byte(i + 1), str:byte(i + 2), str:byte(i + 3)
            cp = (b1 % 0x08) * 262144 + (b2 % 0x40) * 4096 + (b3 % 0x40) * 64 + (b4 % 0x40)
            width = 4
        else
            error("Invalid UTF-8 byte sequence at index " .. i, 3)
        end
        i = i + width
        return cp
    end
end

local function add_languages(pat, langs)
    if type(langs) == "string" then
        langs = { langs }
    end
    if type(langs) ~= "table" or #langs == 0 then return end

    local ls = C.FcLangSetCreate()
    if ls == nil then error("FcLangSetCreate failed", 3) end
    ffi.gc(ls, C.FcLangSetDestroy)

    for _, lang in ipairs(langs) do
        if C.FcLangSetAdd(ls, lang) == 0 then
            error("Failed to add language: " .. tostring(lang), 3)
        end
    end
    C.FcPatternAddLangSet(pat, "lang", ls)
end

local function add_chars(pat, chars)
    if chars == nil then return end
    local cs = C.FcCharSetCreate()
    if cs == nil then error("FcCharSetCreate failed", 3) end
    ffi.gc(cs, C.FcCharSetDestroy)

    if type(chars) == "string" then
        for cp in utf8_codepoints(chars) do
            C.FcCharSetAddChar(cs, cp)
        end
    elseif type(chars) == "table" then
        for _, cp in ipairs(chars) do
            C.FcCharSetAddChar(cs, cp)
        end
    else
        error("chars must be a UTF-8 string or array of Unicode codepoints", 3)
    end
    C.FcPatternAddCharSet(pat, "charset", cs)
end

local function build_pattern(query)
    query = query or {}
    local pat = C.FcPatternCreate()
    if pat == nil then error("FcPatternCreate failed", 3) end
    ffi.gc(pat, C.FcPatternDestroy)

    local families = query.family or query.families
    if type(families) == "string" then
        C.FcPatternAddString(pat, "family", families)
    elseif type(families) == "table" then
        for _, fam in ipairs(families) do
            C.FcPatternAddString(pat, "family", fam)
        end
    end

    if query.style then
        C.FcPatternAddString(pat, "style", query.style)
    end

    if query.postscript_name then
        C.FcPatternAddString(pat, "postscriptname", query.postscript_name)
    end

    local weight = resolve_enum(query.weight, WEIGHT)
    if weight then
        C.FcPatternAddInteger(pat, "weight", weight)
    end

    local slant = resolve_enum(query.slant, SLANT)
    if slant then
        C.FcPatternAddInteger(pat, "slant", slant)
    end

    local width = resolve_enum(query.width, WIDTH)
    if width then
        C.FcPatternAddInteger(pat, "width", width)
    end

    local spacing = resolve_enum(query.spacing, SPACING)
    if spacing then
        C.FcPatternAddInteger(pat, "spacing", spacing)
    end

    if query.monospace ~= nil then
        C.FcPatternAddInteger(pat, "spacing", query.monospace and SPACING.mono or SPACING.proportional)
    end

    if query.scalable ~= nil then
        C.FcPatternAddBool(pat, "scalable", query.scalable and 1 or 0)
    end

    if query.size ~= nil then
        C.FcPatternAddDouble(pat, "size", tonumber(query.size))
    end

    if query.dpi ~= nil then
        C.FcPatternAddDouble(pat, "dpi", tonumber(query.dpi))
    end

    add_languages(pat, query.lang or query.languages)
    add_chars(pat, query.chars or query.codepoints)

    -- Allow arbitrary extra raw FontConfig properties if supplied
    if type(query.extra) == "table" then
        for prop, val in pairs(query.extra) do
            local t = type(val)
            if t == "string" then
                C.FcPatternAddString(pat, prop, val)
            elseif t == "number" then
                if math.floor(val) == val then
                    C.FcPatternAddInteger(pat, prop, val)
                else
                    C.FcPatternAddDouble(pat, prop, val)
                end
            elseif t == "boolean" then
                C.FcPatternAddBool(pat, prop, val and 1 or 0)
            end
        end
    end

    return pat
end

local function extract_string_list(pat, prop)
    local out = {}
    local str_ptr = ffi.new("FcChar8*[1]")
    local idx = 0
    while C.FcPatternGetString(pat, prop, idx, str_ptr) == C.FcResultMatch do
        if str_ptr[0] ~= nil then
            out[#out + 1] = ffi.string(str_ptr[0])
        end
        idx = idx + 1
    end
    return out
end

local function extract_lang_list(pat)
    local ls_ptr = ffi.new("FcLangSet*[1]")
    if C.FcPatternGetLangSet(pat, "lang", 0, ls_ptr) ~= C.FcResultMatch or ls_ptr[0] == nil then
        return {}
    end
    local str_set = C.FcLangSetGetLangs(ls_ptr[0])
    if str_set == nil then return {} end

    local list = C.FcStrListCreate(str_set)
    if list == nil then
        C.FcStrSetDestroy(str_set)
        return {}
    end

    local langs = {}
    while true do
        local s = C.FcStrListNext(list)
        if s == nil then break end
        langs[#langs + 1] = ffi.string(s)
    end

    C.FcStrListDone(list)
    C.FcStrSetDestroy(str_set)
    return langs
end

local function pattern_to_table(pat, fields)
    fields = fields or DEFAULT_FIELDS
    local want = {}
    for _, f in ipairs(fields) do
        want[f] = true
    end

    local info = {}

    if want.file then
        local file_ptr = ffi.new("FcChar8*[1]")
        if C.FcPatternGetString(pat, "file", 0, file_ptr) == C.FcResultMatch and file_ptr[0] ~= nil then
            info.file = ffi.string(file_ptr[0])
        end
    end

    if want.family then
        local families = extract_string_list(pat, "family")
        info.families = families
        info.family = families[1]
    end

    if want.style then
        local styles = extract_string_list(pat, "style")
        info.styles = styles
        info.style = styles[1]
    end

    if want.fullname then
        local fn_ptr = ffi.new("FcChar8*[1]")
        if C.FcPatternGetString(pat, "fullname", 0, fn_ptr) == C.FcResultMatch and fn_ptr[0] ~= nil then
            info.fullname = ffi.string(fn_ptr[0])
        end
    end

    if want.postscriptname then
        local ps_ptr = ffi.new("FcChar8*[1]")
        if C.FcPatternGetString(pat, "postscriptname", 0, ps_ptr) == C.FcResultMatch and ps_ptr[0] ~= nil then
            info.postscript_name = ffi.string(ps_ptr[0])
        end
    end

    local int_ptr = ffi.new("int[1]")
    if want.weight and C.FcPatternGetInteger(pat, "weight", 0, int_ptr) == C.FcResultMatch then
        info.weight = int_ptr[0]
    end
    if want.slant and C.FcPatternGetInteger(pat, "slant", 0, int_ptr) == C.FcResultMatch then
        info.slant = int_ptr[0]
        info.italic = (int_ptr[0] ~= 0)
    end
    if want.width and C.FcPatternGetInteger(pat, "width", 0, int_ptr) == C.FcResultMatch then
        info.width = int_ptr[0]
    end
    if want.spacing and C.FcPatternGetInteger(pat, "spacing", 0, int_ptr) == C.FcResultMatch then
        info.spacing = int_ptr[0]
        info.monospace = (int_ptr[0] == SPACING.mono or int_ptr[0] == SPACING.charcell)
    end
    if want.index and C.FcPatternGetInteger(pat, "index", 0, int_ptr) == C.FcResultMatch then
        info.index = int_ptr[0]
    end

    if want.scalable then
        local bool_ptr = ffi.new("FcBool[1]")
        if C.FcPatternGetBool(pat, "scalable", 0, bool_ptr) == C.FcResultMatch then
            info.scalable = (bool_ptr[0] ~= 0)
        end
    end

    if want.lang then
        info.languages = extract_lang_list(pat)
    end

    return info
end

function M.new(config)
    local cfg = config
    if cfg == nil then
        cfg = C.FcInitLoadConfigAndFonts()
        if cfg == nil then
            error("Failed to initialize FontConfig configuration and fonts", 2)
        end
    end

    local self = setmetatable({ _config = cfg }, { __index = M })
    return self
end

function M:match(query, opts)
    opts = opts or {}
    local pat = build_pattern(query)

    if opts.substitute ~= false then
        C.FcConfigSubstitute(self._config, pat, C.FcMatchPattern)
        C.FcDefaultSubstitute(pat)
    end

    local res = ffi.new("FcResult[1]")
    local matched = C.FcFontMatch(self._config, pat, res)
    if matched == nil or res[0] ~= C.FcResultMatch then
        return nil
    end
    ffi.gc(matched, C.FcPatternDestroy)

    if opts.font_substitute ~= false then
        C.FcConfigSubstitute(self._config, matched, C.FcMatchFont)
    end

    return pattern_to_table(matched, opts.fields)
end

--- List all installed fonts matching `query`.
function M:list(query, opts)
    opts = opts or {}
    local pat = query and build_pattern(query) or nil
    local fields = opts.fields or DEFAULT_FIELDS

    local os = C.FcObjectSetCreate()
    if os == nil then error("FcObjectSetCreate failed", 2) end
    for _, field in ipairs(fields) do
        C.FcObjectSetAdd(os, field)
    end

    local fs = C.FcFontList(self._config, pat, os)
    C.FcObjectSetDestroy(os)

    if fs == nil then
        return {}
    end
    ffi.gc(fs, C.FcFontSetDestroy)

    local results = {}
    for i = 0, fs.nfont - 1 do
        local font_pat = fs.fonts[i]
        if font_pat ~= nil then
            results[#results + 1] = pattern_to_table(font_pat, fields)
        end
    end

    return results
end

M.WEIGHT = WEIGHT
M.SLANT = SLANT
M.WIDTH = WIDTH
M.SPACING = SPACING

return M
