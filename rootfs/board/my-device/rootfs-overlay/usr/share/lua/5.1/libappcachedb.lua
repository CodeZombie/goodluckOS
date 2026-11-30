-- libappcache.lua
-- A library for creating and interacting with the app cache database file.
--
-- TODO: add some common functions:
--      - get current launcher
--      - set launcher
--      - set app to autolaunch
--      - upsert_rows() -- note: takes multiple entries and inserts them in bulk - much faster than doing one upsert_row-per-app

local SimpQL = require("simpql")
local cjson = require("cjson")
local stat = require("posix.sys.stat")

local M = {}

M.DB_PATH  = "/var/lib/goodluckos/apps.sqlite"

M.DATABASE_VERSION = 1 -- if you make ANY changes to the schema (the tables defined below), you MUST increment this value.

local apps_table = {
    name = "apps",
    identity_key = "command",
    columns = {
        {
            name = "id",
            type = SimpQL.TYPE.INTEGER,
            sql = "PRIMARY KEY",
        },
        {
            name = "command",
            type = SimpQL.TYPE.TEXT,
            sql = "NOT NULL UNIQUE",
            on_update = SimpQL.UPDATE_STRATEGY.KEEP,
        },
        {
            -- The path to this app's file or directory.
            -- The correct value for this field is whatever file/dir that, if deleted, would remove the app from the system.
            name = "path",
            type = SimpQL.TYPE.TEXT,
            on_update = SimpQL.UPDATE_STRATEGY.KEEP,
        },
        {
            name = "name",
            type = SimpQL.TYPE.TEXT,
            sql = "NOT NULL",
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE
        },
        {
            name = "category",
            type = SimpQL.TYPE.TEXT,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE
        },
        {
            name = "description",
            type = SimpQL.TYPE.TEXT,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE,
        },
        {
            name = "icon",
            type = SimpQL.TYPE.TEXT,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE,
        },
        {
            name = "launcher",
            type = SimpQL.TYPE.INTEGER,
            sql = "NOT NULL CHECK (launcher IN (0, 1))",
            default = 0,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE,
        },
        {
            name = "terminal",
            type = SimpQL.TYPE.INTEGER,
            sql = "NOT NULL CHECK (terminal IN (0, 1))",
            default = 0,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE,
        },
        {
            name = "last_scan_id",
            sql = "INTEGER NOT NULL",
            default = 0,
            on_update = SimpQL.UPDATE_STRATEGY.OVERWRITE,
        },
        {
            name = "metadata",
            type = SimpQL.TYPE.JSONB,
            sql = "NOT NULL",
            on_update = SimpQL.UPDATE_STRATEGY.JSONB_MERGE,
        }
    }
}

local active_launcher_table  = {
    name = "active_launcher",
    identity_key = "id",
    columns = {
        {
            name = "id",
            type = SimpQL.TYPE.INTEGER,
            sql = "PRIMARY KEY CHECK (id = 1)",
            default=1,
        },
        {
            name = "app_id",
            type = SimpQL.TYPE.INTEGER,
            sql = "REFERENCES apps(id) ON DELETE SET NULL"
        }
    }
}

local autolaunch_table  = {
    name = "autolaunch",
    identity_key = "id",
    columns = {
        {
            name = "id",
            type = SimpQL.TYPE.INTEGER,
            default=1,
            sql = "PRIMARY KEY CHECK (id = 1)"
        },
        {
            name = "app_id",
            type = SimpQL.TYPE.INTEGER,
            sql = "REFERENCES apps(id) ON DELETE SET NULL"
        }
    }
}

function M.open()
    local db = SimpQL.new()
    local rc = db:open(M.DB_PATH)
    if rc ~= SimpQL.sqlite3.OK then return nil, rc end

    if db:get_database_version() ~= M.DATABASE_VERSION then
        rc = db:apply_schema({
            version = M.DATABASE_VERSION,
            tables = {
                apps_table,
                active_launcher_table,
                autolaunch_table
            }
        })
        if rc then return nil, rc end
    end

    stat.chmod(M.DB_PATH, tonumber("666", 8))

    return db, nil
end

function M.get_app_categories()
    local db, err = M.open()
    if err then return nil, err end
    categories = {}
    for row in db.connection:nrows("SELECT DISTINCT category FROM apps WHERE category IS NOT NULL") do
        table.insert(categories, row.category)
    end
    db.connection:close()
    return categories
end

function M.get_apps_in_category(category)
    local db, err = M.open()
    if err then return nil, err end
    apps = {}
    for app in db.connection:nrows(string.format("SELECT *, json(metadata) AS metadata_json FROM apps WHERE category = \"%s;", category)) do
        if app.metadata_json then
            app.metadata = cjson.decode(app.metadata_json)
        else
            app.metadata = {}
        end
        app.metadata_json = nil
        table.insert(apps, app)
    end
    db.connection:close()
    return apps
end

return M
