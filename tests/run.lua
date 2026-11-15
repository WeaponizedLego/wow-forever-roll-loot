-- Runs every tests/test_*.lua, each in its own Lua process. From the repository root:
--   lua tests/run.lua
local windows = package.config:sub(1, 1) == "\\"
local list = io.popen(windows and 'dir /b tests\\test_*.lua' or 'ls tests/test_*.lua')
local files = {}
for line in list:lines() do
    files[#files + 1] = line:match("([^/\\]+)$")
end
list:close()
table.sort(files)

local lua = arg[-1] or "lua"
local failed = {}
for _, file in ipairs(files) do
    print("=== " .. file)
    local ok = os.execute('"' .. lua .. '" tests/' .. file)
    if ok ~= true and ok ~= 0 then failed[#failed + 1] = file end
end
print(#failed == 0 and ("\nEvery test file passed (" .. #files .. ").") or ("\nFAILED: " .. table.concat(failed, ", ")))
os.exit(#failed == 0 and 0 or 1)
