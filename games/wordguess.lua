-- A five-letter word guessing game, for MK menu command 177 (Run Lua program):
--     games\wordguess.lua            the word of the day (the same for every caller)
--     games\wordguess.lua random     a different word every time
-- Green = right letter in the right place, yellow = in the word elsewhere, grey = not in it.
-- Uses io.read, term.color and its word lists only, so it works on any caller's terminal.

-- the word lists sit next to this program (a Lua program can read only its own folder):
--   wordguess-guesses.txt   every five-letter word of the ENABLE list (public domain): what a caller may type
--   wordguess-answers.txt   the common ones among them: what the secret word is chosen from
local function load_words(name)
  local list, set = {}, {}
  local f = io.open(name)
  if not f then print("  The word list " .. name .. " is missing."); os.exit(1) end
  for w in f:lines() do
    w = w:lower():gsub("%s", "")
    if #w == 5 then list[#list + 1] = w; set[w] = true end
  end
  f:close()
  return list, set
end
local WORDS = load_words("wordguess-answers.txt")
local _, SET = load_words("wordguess-guesses.txt")
for _, w in ipairs(WORDS) do SET[w] = true end

local GREEN, YELLOW, GREY, WHITE = 2, 14, 8, 7
local TRIES = 6

-- the secret: by day (UTC) unless "random" was asked for
if arg[1] == "random" then math.randomseed(os.time(), math.floor(os.clock() * 1e6)) end
local day = os.time() // 86400
local secret = WORDS[(arg[1] == "random" and math.random(#WORDS)) or (day * 7919 % #WORDS + 1)]

-- score a guess: "g" right place, "y" elsewhere, "-" not in the word (repeated letters counted as in the real game)
local function score(guess)
  local res, left = {}, {}
  for i = 1, 5 do
    local s, g = secret:sub(i, i), guess:sub(i, i)
    if s == g then res[i] = "g" else res[i] = "-"; left[s] = (left[s] or 0) + 1 end
  end
  for i = 1, 5 do
    local g = guess:sub(i, i)
    if res[i] == "-" and (left[g] or 0) > 0 then res[i] = "y"; left[g] = left[g] - 1 end
  end
  return res
end

local COLOR = { g = GREEN, y = YELLOW, ["-"] = GREY }
local seen = {}      -- best result so far for each letter, for the keyboard line

local function show(guess, res)
  for i = 1, 5 do
    local c, r = guess:sub(i, i), res[i]
    term.color(0, r == "g" and GREEN or r == "y" and 6 or 7)   -- dark text on a coloured block
    io.write(" ", c:upper(), " ")
    term.color(WHITE, 0)
    io.write(" ")
    local rank = { ["-"] = 1, y = 2, g = 3 }
    if (rank[seen[c]] or 0) < rank[r] then seen[c] = r end
  end
  print()
end

local function keyboard()
  for _, row in ipairs { "qwertyuiop", "asdfghjkl", "zxcvbnm" } do
    io.write("  ")
    for c in row:gmatch(".") do
      term.color(seen[c] and COLOR[seen[c]] or WHITE, 0)
      io.write(c:upper(), " ")
    end
    print()
  end
  term.color(WHITE, 0)
end

print()
term.color(15, 0); print("  W O R D   G U E S S"); term.color(WHITE, 0)
print("  Find the five-letter word in " .. TRIES .. " tries.  Type 'q' to give up.")
print()

local n = 0
while n < TRIES do
  io.write("  Guess ", n + 1, "/", TRIES, ": ")
  local line = io.read()
  if line == nil then return end                      -- the caller is gone
  local guess = line:lower():gsub("%s", "")
  if guess == "q" then break end
  if #guess ~= 5 or guess:find("%A") then
    print("  Five letters, please.")
  elseif not SET[guess] then
    print("  Not in my word list.")
  else
    n = n + 1
    io.write("            ")
    show(guess, score(guess))
    if guess == secret then
      print()
      print("  Got it in " .. n .. (n == 1 and " try!" or " tries!"))
      return
    end
    keyboard()
  end
end
print()
print("  The word was " .. secret:upper() .. ".")
