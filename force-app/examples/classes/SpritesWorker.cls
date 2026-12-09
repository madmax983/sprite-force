/**
 * @description Sets up a worker sprite. The worker is a sprite service that stays on the sprite. It takes jobs
 * from a folder queue and runs only the task scripts that you install. SpritesWorkerJob sends jobs to it.
 *
 * Do the setup one time, for example in Anonymous Apex:
 * `SpritesWorker.install('my-worker', new Map<String, Blob>{ 'report.py' => scriptBody });`
 * Run it again to add or change tasks. A new install restarts the worker. Jobs that run during the restart fail.
 *
 * Folders on the sprite (see the static resource SpritesWorkerScript):
 * `bin/worker.py`, `tasks/`, `inbox/`, `running/`, `done/`, and `jobs/<jobId>/`, all in `ROOT`.
 */
public with sharing class SpritesWorker {
    /** @description Folder of the worker on the sprite. */
    public static final String ROOT = '/var/tmp/salesforce-worker';
    /** @description Folder that holds the job folders. */
    public static final String JOBS_ROOT = ROOT + '/jobs';
    /** @description Name of the worker service. */
    public static final String SERVICE_NAME = 'salesforce-worker';
    /** @description Static resource that holds the worker script. */
    public static final String SCRIPT_RESOURCE = 'SpritesWorkerScript';
    /** @description Jobs that run at the same time, by default. */
    public static final Integer DEFAULT_MAX_PARALLEL = 2;
    /** @description `install` started a new worker. */
    public static final String INSTALL_STARTED = 'started';
    /** @description `install` restarted a worker that ran. */
    public static final String INSTALL_RESTARTED = 'restarted';
    private static final String START_LOG_DURATION = '1s';
    private static final String FOLDER_MODE = '777';
    private static final Pattern TASK_NAME = Pattern.compile('^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

    /**
     * @description Installs or updates the worker with the default client and settings.
     * @param spriteName Sprite name. The method creates the sprite if it does not exist.
     * @param tasks Task scripts by file name. `.py` runs with python3, `.sh` with sh.
     * @return `INSTALL_STARTED` or `INSTALL_RESTARTED`.
     */
    public static String install(String spriteName, Map<String, Blob> tasks) {
        return install(new SpritesClient(), spriteName, tasks, DEFAULT_MAX_PARALLEL);
    }

    /**
     * @description Installs or updates the worker.
     * @param client The client.
     * @param spriteName Sprite name. The method creates the sprite if it does not exist.
     * @param tasks Task scripts by file name. `.py` runs with python3, `.sh` with sh.
     * @param maxParallel Jobs that run at the same time. 1 or more.
     * @return `INSTALL_STARTED` or `INSTALL_RESTARTED`.
     * @throws SpritesException If an argument is not valid, or a callout fails.
     */
    public static String install(
        SpritesClient client,
        String spriteName,
        Map<String, Blob> tasks,
        Integer maxParallel
    ) {
        SpritesValidator.requireText(spriteName, 'spriteName');
        if (tasks == null || tasks.isEmpty()) {
            throw new SpritesException('Sprites: install at least one task.');
        }
        for (String name : tasks.keySet()) {
            checkTaskName(name);
            if (tasks.get(name) == null) {
                throw new SpritesException('Sprites: the task ' + name + ' has no content.');
            }
        }
        if (maxParallel == null || maxParallel < 1) {
            throw new SpritesException('Sprites: maxParallel must be 1 or more.');
        }
        Blob script = [SELECT Body FROM StaticResource WHERE Name = :SCRIPT_RESOURCE WITH USER_MODE LIMIT 1].Body;

        SpritesOffloadSteps.getOrCreateSprite(client, spriteName);
        writeFile(client, spriteName, ROOT + '/bin/worker.py', script);
        List<String> names = new List<String>(tasks.keySet());
        names.sort();
        for (String name : names) {
            writeFile(client, spriteName, ROOT + '/tasks/' + name, tasks.get(name));
        }
        // The file system API and the service can use different Linux users. Both must read and write here.
        client.files()
            .changeMode(spriteName, new SpritesFileSystemModels.ChmodRequest(ROOT, FOLDER_MODE).withRecursive(true));

        SpritesServiceModels.ServiceRequest request = new SpritesServiceModels.ServiceRequest('python3')
            .withArgs(new List<String>{ ROOT + '/bin/worker.py', ROOT, '--max-parallel', String.valueOf(maxParallel) })
            .withDir(ROOT);
        SpritesServiceModels.ServiceStartResult started;
        try {
            started = client.services().createService(spriteName, SERVICE_NAME, request, START_LOG_DURATION);
        } catch (SpritesApiException e) {
            if (e.statusCode != 409) {
                throw e;
            }
            // The service runs another command, for example with another maxParallel. Stop it. Start the new one.
            client.services().stopService(spriteName, SERVICE_NAME, null);
            client.services().createService(spriteName, SERVICE_NAME, request, START_LOG_DURATION);
            return INSTALL_RESTARTED;
        }
        if (!started.alreadyRunning) {
            return INSTALL_STARTED;
        }
        // The service runs the same command with the old script. A restart loads the new script.
        client.services().restartService(spriteName, SERVICE_NAME, START_LOG_DURATION);
        return INSTALL_RESTARTED;
    }

    /**
     * @description Tells if the worker service runs.
     * @param client The client.
     * @param spriteName Sprite name.
     * @return True if the service status is `running`. False if it has another status or does not exist.
     * @throws SpritesApiException For an API error other than 404.
     */
    public static Boolean isRunning(SpritesClient client, String spriteName) {
        try {
            SpritesServiceModels.Service service = client.services().getService(spriteName, SERVICE_NAME);
            return service.state != null && service.state.status == SpritesServiceModels.STATUS_RUNNING;
        } catch (SpritesApiException e) {
            if (e.statusCode == 404) {
                return false;
            }
            throw e;
        }
    }

    /**
     * @description Checks a task name. The name is a file name in the `tasks` folder.
     * @param name Task name: 1 to 64 letters, digits, `_`, `.`, or `-`. It cannot start with `.`, `_`, or `-`.
     * @throws SpritesException If the name is not valid.
     */
    public static void checkTaskName(String name) {
        if (name == null || !TASK_NAME.matcher(name).matches()) {
            throw new SpritesException(
                'Sprites: the task name "' + name + '" is not valid. Use 1 to 64 letters, digits, "_", ".", or "-".'
            );
        }
    }

    private static void writeFile(SpritesClient client, String spriteName, String path, Blob content) {
        client.files()
            .writeFile(spriteName, new SpritesFileSystemModels.WriteFileRequest(path, content).withMkdirParents(true));
    }
}
