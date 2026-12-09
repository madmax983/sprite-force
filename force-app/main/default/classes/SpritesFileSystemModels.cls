/**
 * @description Models of the file system operations.
 * Boolean setters copy API fields. They are not behavior flags.
 */
@SuppressWarnings('PMD.AvoidBooleanMethodParameters')
public with sharing class SpritesFileSystemModels {
    /** @description Entry type `file`. */
    public static final String ENTRY_TYPE_FILE = 'file';
    /** @description Entry type `directory`. */
    public static final String ENTRY_TYPE_DIRECTORY = 'directory';
    /**
     * @description Settings of `readFile`.
     */
    public class ReadFileRequest {
        /** @description File path. Required. */
        public String path;
        /** @description Directory for relative paths. API default: `/home/sprite`. */
        public String workingDir;
        /** @description First byte of a range, or null. */
        public Long rangeStart;
        /** @description Last byte of a range (included), or null for the file end. */
        public Long rangeEnd;

        /**
         * @description Makes a request.
         * @param path File path.
         */
        public ReadFileRequest(String path) {
            this.path = path;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public ReadFileRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /**
         * @description Sets a byte range. The client sends a `Range` header.
         * @param rangeStart First byte. Required.
         * @param rangeEnd Last byte (included). Null reads to the file end.
         * @return This request.
         */
        public ReadFileRequest withRange(Long rangeStart, Long rangeEnd) {
            if (rangeStart == null || rangeStart < 0 || (rangeEnd != null && rangeEnd < rangeStart)) {
                throw new SpritesException('Sprites: the byte range is not valid.');
            }
            this.rangeStart = rangeStart;
            this.rangeEnd = rangeEnd;
            return this;
        }

        /** @description Gives the `Range` header value. @return The value, or null. */
        public String getRangeHeader() {
            if (rangeStart == null) {
                return null;
            }
            return 'bytes=' + rangeStart + '-' + (rangeEnd == null ? '' : String.valueOf(rangeEnd));
        }
    }

    /**
     * @description Settings of `writeFile`.
     */
    public class WriteFileRequest {
        /** @description File path. Required. */
        public String path;
        /** @description File bytes. Required. Use an empty Blob for an empty file. */
        public Blob content;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Octal permissions, for example `0644`. */
        public String mode;
        /** @description Make parent directories. API default: true. */
        public Boolean mkdirParents;
        /** @description Write as root. API default: false. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param path File path.
         * @param content File bytes.
         */
        public WriteFileRequest(String path, Blob content) {
            this.path = path;
            this.content = content;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public WriteFileRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the permissions. @param mode Octal mode. @return This request. */
        public WriteFileRequest withMode(String mode) {
            this.mode = mode;
            return this;
        }

        /** @description Sets the parent directory flag. @param mkdirParents Flag. @return This request. */
        public WriteFileRequest withMkdirParents(Boolean mkdirParents) {
            this.mkdirParents = mkdirParents;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public WriteFileRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }
    }

    /**
     * @description Settings of `listDirectory`.
     */
    public class ListDirectoryRequest {
        /** @description Directory path. Null uses the working directory. */
        public String path;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Glob filter, for example `*.txt`. */
        public String pattern;
        /** @description List subdirectories too. */
        public Boolean recursive;

        /**
         * @description Makes a request.
         * @param path Directory path. Can be null.
         */
        public ListDirectoryRequest(String path) {
            this.path = path;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public ListDirectoryRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the glob filter. @param pattern Glob. @return This request. */
        public ListDirectoryRequest withPattern(String pattern) {
            this.pattern = pattern;
            return this;
        }

        /** @description Sets the recursive flag. @param recursive Flag. @return This request. */
        public ListDirectoryRequest withRecursive(Boolean recursive) {
            this.recursive = recursive;
            return this;
        }
    }

    /**
     * @description Settings of `deleteFile`.
     */
    public class DeleteFileRequest {
        /** @description Path or glob. Required. */
        public String path;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Delete directories and their contents. */
        public Boolean recursive;
        /** @description Delete as root. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param path Path or glob.
         */
        public DeleteFileRequest(String path) {
            this.path = path;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public DeleteFileRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the recursive flag. @param recursive Flag. @return This request. */
        public DeleteFileRequest withRecursive(Boolean recursive) {
            this.recursive = recursive;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public DeleteFileRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }
    }

    /**
     * @description Body of `renameFile`.
     */
    public class RenameRequest {
        /** @description Source path. Required. */
        public String source;
        /** @description Target path. Required. */
        public String dest;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Rename as root. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param source Source path.
         * @param dest Target path.
         */
        public RenameRequest(String source, String dest) {
            this.source = source;
            this.dest = dest;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public RenameRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public RenameRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'source' => source, 'dest' => dest };
            SpritesJson.putIfNotNull(m, 'workingDir', workingDir);
            SpritesJson.putIfNotNull(m, 'asRoot', asRoot);
            return m;
        }
    }

    /**
     * @description Body of `copyFile`.
     */
    public class CopyRequest {
        /** @description Source path. Required. */
        public String source;
        /** @description Target path. Required. */
        public String dest;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Copy directories and their contents. */
        public Boolean recursive;
        /** @description Keep mode, owner, and times. */
        public Boolean preserveAttrs;
        /** @description Copy as root. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param source Source path.
         * @param dest Target path.
         */
        public CopyRequest(String source, String dest) {
            this.source = source;
            this.dest = dest;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public CopyRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the recursive flag. @param recursive Flag. @return This request. */
        public CopyRequest withRecursive(Boolean recursive) {
            this.recursive = recursive;
            return this;
        }

        /** @description Sets the attribute flag. @param preserveAttrs Flag. @return This request. */
        public CopyRequest withPreserveAttrs(Boolean preserveAttrs) {
            this.preserveAttrs = preserveAttrs;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public CopyRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'source' => source, 'dest' => dest };
            SpritesJson.putIfNotNull(m, 'workingDir', workingDir);
            SpritesJson.putIfNotNull(m, 'recursive', recursive);
            SpritesJson.putIfNotNull(m, 'preserveAttrs', preserveAttrs);
            SpritesJson.putIfNotNull(m, 'asRoot', asRoot);
            return m;
        }
    }

    /**
     * @description Body of `changeMode`.
     */
    public class ChmodRequest {
        /** @description Path. Required. */
        public String path;
        /** @description Octal mode, for example `0755`. Required. */
        public String mode;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Change directories and their contents. */
        public Boolean recursive;
        /** @description Change as root. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param path Path.
         * @param mode Octal mode.
         */
        public ChmodRequest(String path, String mode) {
            this.path = path;
            this.mode = mode;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public ChmodRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the recursive flag. @param recursive Flag. @return This request. */
        public ChmodRequest withRecursive(Boolean recursive) {
            this.recursive = recursive;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public ChmodRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'path' => path, 'mode' => mode };
            SpritesJson.putIfNotNull(m, 'workingDir', workingDir);
            SpritesJson.putIfNotNull(m, 'recursive', recursive);
            SpritesJson.putIfNotNull(m, 'asRoot', asRoot);
            return m;
        }
    }

    /**
     * @description Body of `changeOwner`. The owner is a number or a name.
     */
    public class ChownRequest {
        /** @description Path. Required. */
        public String path;
        /** @description User: Integer ID or String name. */
        public Object uid;
        /** @description Group: Integer ID or String name. */
        public Object gid;
        /** @description Directory for relative paths. */
        public String workingDir;
        /** @description Change directories and their contents. */
        public Boolean recursive;
        /** @description Change as root. */
        public Boolean asRoot;

        /**
         * @description Makes a request.
         * @param path Path.
         */
        public ChownRequest(String path) {
            this.path = path;
        }

        /** @description Sets the user ID. @param uid User ID. @return This request. */
        public ChownRequest withUid(Integer uid) {
            this.uid = uid;
            return this;
        }

        /** @description Sets the user name. @param user User name. @return This request. */
        public ChownRequest withUser(String user) {
            this.uid = user;
            return this;
        }

        /** @description Sets the group ID. @param gid Group ID. @return This request. */
        public ChownRequest withGid(Integer gid) {
            this.gid = gid;
            return this;
        }

        /** @description Sets the group name. @param groupName Group name. @return This request. */
        public ChownRequest withGroup(String groupName) {
            this.gid = groupName;
            return this;
        }

        /** @description Sets the working directory. @param workingDir Directory. @return This request. */
        public ChownRequest withWorkingDir(String workingDir) {
            this.workingDir = workingDir;
            return this;
        }

        /** @description Sets the recursive flag. @param recursive Flag. @return This request. */
        public ChownRequest withRecursive(Boolean recursive) {
            this.recursive = recursive;
            return this;
        }

        /** @description Sets the root flag. @param asRoot Flag. @return This request. */
        public ChownRequest withAsRoot(Boolean asRoot) {
            this.asRoot = asRoot;
            return this;
        }

        /** @description Gives the JSON map. @return The map. */
        public Map<String, Object> toMap() {
            Map<String, Object> m = new Map<String, Object>{ 'path' => path };
            SpritesJson.putIfNotNull(m, 'uid', uid);
            SpritesJson.putIfNotNull(m, 'gid', gid);
            SpritesJson.putIfNotNull(m, 'workingDir', workingDir);
            SpritesJson.putIfNotNull(m, 'recursive', recursive);
            SpritesJson.putIfNotNull(m, 'asRoot', asRoot);
            return m;
        }
    }

    /**
     * @description Result of `writeFile`.
     */
    public class WriteResult {
        /** @description Full path. */
        public String path;
        /** @description Size in bytes. */
        public Long size;
        /** @description Permissions. */
        public String mode;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public WriteResult(Map<String, Object> m) {
            path = SpritesJson.getString(m, 'path');
            size = SpritesJson.getLong(m, 'size');
            mode = SpritesJson.getString(m, 'mode');
        }
    }

    /**
     * @description A file or directory.
     */
    public class Entry {
        /** @description Base name. */
        public String name;
        /** @description Full path. */
        public String path;
        /** @description `file` or `directory`. */
        public String type;
        /** @description True for a directory. */
        public Boolean isDir;
        /** @description Size in bytes. */
        public Long size;
        /** @description Permissions text. */
        public String mode;
        /** @description Last change time. */
        public Datetime modTime;

        /**
         * @description Reads an entry from JSON.
         * @param m The JSON map.
         */
        public Entry(Map<String, Object> m) {
            name = SpritesJson.getString(m, 'name');
            path = SpritesJson.getString(m, 'path');
            type = SpritesJson.getString(m, 'type');
            isDir = SpritesJson.getBoolean(m, 'isDir');
            size = SpritesJson.getLong(m, 'size');
            mode = SpritesJson.getString(m, 'mode');
            modTime = SpritesJson.getDatetime(m, 'modTime');
        }
    }

    /**
     * @description Result of `listDirectory`.
     */
    public class DirectoryListing {
        /** @description Listed path. */
        public String path;
        /** @description Count of entries. */
        public Integer count;
        /** @description Entries. Never null. */
        public List<Entry> entries;

        /**
         * @description Reads the listing from JSON.
         * @param m The JSON map.
         */
        public DirectoryListing(Map<String, Object> m) {
            path = SpritesJson.getString(m, 'path');
            count = SpritesJson.getInteger(m, 'count');
            entries = new List<Entry>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'entries')) {
                entries.add(new Entry(item));
            }
        }
    }

    /**
     * @description Result of `deleteFile`.
     */
    public class DeleteResult {
        /** @description Count of deleted paths. */
        public Integer count;
        /** @description Deleted paths. */
        public List<String> deleted;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public DeleteResult(Map<String, Object> m) {
            count = SpritesJson.getInteger(m, 'count');
            deleted = SpritesJson.getStringList(m, 'deleted');
        }
    }

    /**
     * @description Result of `renameFile`.
     */
    public class RenameResult {
        /** @description Source path. */
        public String source;
        /** @description Target path. */
        public String dest;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public RenameResult(Map<String, Object> m) {
            source = SpritesJson.getString(m, 'source');
            dest = SpritesJson.getString(m, 'dest');
        }
    }

    /**
     * @description One copied path.
     */
    public class CopyItem {
        /** @description Source path. */
        public String source;
        /** @description Target path. */
        public String dest;

        /**
         * @description Reads the item from JSON.
         * @param m The JSON map.
         */
        public CopyItem(Map<String, Object> m) {
            source = SpritesJson.getString(m, 'source');
            dest = SpritesJson.getString(m, 'dest');
        }
    }

    /**
     * @description Result of `copyFile`.
     */
    public class CopyResult {
        /** @description Count of copied paths. */
        public Integer count;
        /** @description Total bytes. */
        public Long totalBytes;
        /** @description Copied paths. Never null. */
        public List<CopyItem> copied;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public CopyResult(Map<String, Object> m) {
            count = SpritesJson.getInteger(m, 'count');
            totalBytes = SpritesJson.getLong(m, 'totalBytes');
            copied = new List<CopyItem>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'copied')) {
                copied.add(new CopyItem(item));
            }
        }
    }

    /**
     * @description One changed path of `changeMode`.
     */
    public class ChmodItem {
        /** @description Path. */
        public String path;
        /** @description New mode. */
        public String mode;

        /**
         * @description Reads the item from JSON.
         * @param m The JSON map.
         */
        public ChmodItem(Map<String, Object> m) {
            path = SpritesJson.getString(m, 'path');
            mode = SpritesJson.getString(m, 'mode');
        }
    }

    /**
     * @description Result of `changeMode`.
     */
    public class ChmodResult {
        /** @description Count of changed paths. */
        public Integer count;
        /** @description Changed paths. Never null. */
        public List<ChmodItem> affected;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public ChmodResult(Map<String, Object> m) {
            count = SpritesJson.getInteger(m, 'count');
            affected = new List<ChmodItem>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'affected')) {
                affected.add(new ChmodItem(item));
            }
        }
    }

    /**
     * @description One changed path of `changeOwner`.
     */
    public class ChownItem {
        /** @description Path. */
        public String path;
        /** @description New user ID. */
        public Integer uid;
        /** @description New group ID. */
        public Integer gid;

        /**
         * @description Reads the item from JSON.
         * @param m The JSON map.
         */
        public ChownItem(Map<String, Object> m) {
            path = SpritesJson.getString(m, 'path');
            uid = SpritesJson.getInteger(m, 'uid');
            gid = SpritesJson.getInteger(m, 'gid');
        }
    }

    /**
     * @description Result of `changeOwner`.
     */
    public class ChownResult {
        /** @description Count of changed paths. */
        public Integer count;
        /** @description Changed paths. Never null. */
        public List<ChownItem> affected;

        /**
         * @description Reads the result from JSON.
         * @param m The JSON map.
         */
        public ChownResult(Map<String, Object> m) {
            count = SpritesJson.getInteger(m, 'count');
            affected = new List<ChownItem>();
            for (Map<String, Object> item : SpritesJson.getMapListOrEmpty(m, 'affected')) {
                affected.add(new ChownItem(item));
            }
        }
    }
}
