package cloud.apocalipse.pz.npc.content;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.j2se.MathLib;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.stdlib.*;
import se.krka.kahlua.vm.*;

/** Actor-owned interpreter for the bundled decision fork. Independent of mod Lua globals. */
public final class ALifeLua {
    private final J2SEPlatform platform = J2SEPlatform.getInstance();
    private final KahluaTable environment = platform.newTable();
    private final KahluaThread thread;
    private final Map<String, Object> modules = new HashMap<>();
    private final Set<String> loading = new HashSet<>();
    private final Set<String> reportedProtectedErrors = new HashSet<>();
    private final java.util.Random random = new java.util.Random();

    public ALifeLua(Path stdlib) throws IOException {
        environment.rawset("_G", environment);
        MathLib.register(platform, environment);
        BaseLib.register(environment);
        RandomLib.register(platform, environment);
        StringLib.register(platform, environment);
        CoroutineLib.register(platform, environment);
        OsLib.register(platform, environment);
        TableLib.register(platform, environment);
        LuaCompiler.register(environment);
        thread = new KahluaThread(platform, environment);
        try (InputStream source = java.nio.file.Files.newInputStream(stdlib)) {
            call(LuaCompiler.loadis(source, "stdlib.lua", environment,
                    new ChunkOrigin("stdlib.lua", stdlib.toString(), null)));
        }
        // Native Lua provides this separately from Kahlua's random object.
        environment.rawset("ZombRandBetween", (JavaFunction) (frame, count) -> {
            if (count != 2 || !(frame.get(0) instanceof Double minimum) || !(frame.get(1) instanceof Double maximum)
                    || !Double.isFinite(minimum) || !Double.isFinite(maximum)) {
                throw new IllegalArgumentException("Expected two finite random bounds");
            }
            long low = minimum.longValue(), high = maximum.longValue();
            return frame.push((double) (low < high ? random.nextLong(low, high) : low));
        });
        environment.rawset("require", (JavaFunction) (frame, count) -> {
            if (count != 1 || !(frame.get(0) instanceof String module)) {
                throw new IllegalArgumentException("Expected bundled Lua module name");
            }
            try {
                return frame.push(require(module));
            } catch (IOException failure) {
                throw new IllegalStateException(failure);
            }
        });
        environment.rawset("__headlessProtectedError", (JavaFunction) (frame, count) -> {
            Object function = frame.get(0);
            String location = String.valueOf(function);
            if (function instanceof LuaClosure closure) {
                var prototype = closure.prototype;
                location = prototype.origin.file() + ":" + (prototype.lines.length == 0 ? 0 : prototype.lines[0]);
            }
            String error = location + " " + frame.get(1) + " " + (count > 2 ? frame.get(2) : "");
            if (reportedProtectedErrors.size() < 32 && reportedProtectedErrors.add(error)) {
                System.err.println("ALIFE_LUA_PROTECTED_ERROR " + error);
            }
            return 0;
        });
        evaluate("""
                local native = pcall
                local report = __headlessProtectedError
                __headlessProtectedError = nil
                pcall = function(fn, ...)
                    local function checked(...)
                        if not select(1, ...) then report(fn, select(2,...), select(3,...)) end
                        return ...
                    end
                    return checked(native(fn,...))
                end
                """, "headless-protected-errors");
    }

    public Object require(String module) throws IOException {
        if (!module.matches("(?:ProjectALife|HeadlessNPC)(?:/[A-Za-z0-9_]+)+")) {
            throw new IOException("Invalid bundled Lua module: " + module);
        }
        if (modules.containsKey(module)) return modules.get(module);
        if (!loading.add(module)) throw new IOException("Circular Lua require: " + module);
        try (InputStream source = ALifeLua.class.getResourceAsStream("/lua/" + module + ".lua")) {
            if (source == null) throw new IOException("Missing bundled Lua module: " + module);
            String name = module + ".lua";
            Object result = call(LuaCompiler.loadis(source, name, environment,
                    new ChunkOrigin(name, "/lua/" + name, null)));
            if (result == null) result = Boolean.TRUE;
            modules.put(module, result);
            return result;
        } finally {
            loading.remove(module);
        }
    }

    public Object call(Object function, Object... arguments) throws IOException {
        Object[] result = thread.pcall(function, arguments);
        if (!Boolean.TRUE.equals(result[0])) {
            throw new IOException("A-Life Lua error: " + java.util.Arrays.toString(result));
        }
        return result.length > 1 ? result[1] : null;
    }

    public Object evaluate(String source, String name) throws IOException {
        return call(LuaCompiler.loadstring(source, name, environment, new ChunkOrigin(name, name, null)));
    }

    public KahluaTable table() {
        return platform.newTable();
    }
}
