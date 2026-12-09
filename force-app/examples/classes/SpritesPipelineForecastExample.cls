/**
 * @description End-to-end example. Sends the open pipeline of an account to a sprite. A Python script runs a
 * Monte Carlo forecast there. The result comes back as a JSON file on the account.
 *
 * The simulation is CPU work that is too heavy for Apex limits. The sprite does it, and Salesforce only moves
 * the data.
 *
 * Usage (Anonymous Apex):
 * `Id asyncJobId = SpritesPipelineForecastExample.run(accountId, 200000);`
 */
public with sharing class SpritesPipelineForecastExample {
    /** @description Static resource that holds the Python script. */
    public static final String SCRIPT_RESOURCE = 'SpritesForecastScript';
    /** @description Maximum simulation runs. */
    public static final Integer MAX_SIMULATIONS = 1000000;
    /** @description Maximum value of deals times simulations. The script needs about 1 minute for each 10^9. */
    public static final Long MAX_WORK = 500000000L;
    private static final String CSV_FILE = 'opportunities.csv';
    private static final String SCRIPT_FILE = 'forecast.py';
    private static final String OUTPUT_FILE = 'forecast.json';

    /**
     * @description Starts the forecast job.
     * @param accountId The account. The job reads its open opportunities and saves the result on it.
     * @param simulations Simulation runs. 1 to 1000000.
     * @return The ID of the first Queueable job.
     * @throws SpritesException If the simulation count is not valid or too large for the deal count, or the
     * account has no open opportunities.
     */
    public static Id run(Id accountId, Integer simulations) {
        if (simulations == null || simulations < 1 || simulations > MAX_SIMULATIONS) {
            throw new SpritesException('Sprites: simulations must be 1 to ' + MAX_SIMULATIONS + '.');
        }
        List<Opportunity> pipeline = [
            SELECT Name, StageName, Amount, Probability, CloseDate
            FROM Opportunity
            WHERE AccountId = :accountId AND IsClosed = FALSE
            WITH USER_MODE
            ORDER BY CloseDate
            LIMIT 50000
        ];
        if (pipeline.isEmpty()) {
            throw new SpritesException('Sprites: the account has no open opportunities.');
        }
        checkWorkSize(pipeline.size(), simulations);
        StaticResource script = [SELECT Body FROM StaticResource WHERE Name = :SCRIPT_RESOURCE WITH USER_MODE LIMIT 1];

        String jobId = 'forecast-' + EncodingUtil.convertToHex(Crypto.generateAesKey(128)).left(12);
        SpritesOffloadSpec spec = new SpritesOffloadSpec(
                jobId,
                new List<String>{ 'python3', SCRIPT_FILE, CSV_FILE, OUTPUT_FILE, String.valueOf(simulations) },
                OUTPUT_FILE,
                SpritesSaveAsFileHandler.class.getName()
            )
            .withInput(CSV_FILE, Blob.valueOf(toCsv(pipeline)))
            .withInput(SCRIPT_FILE, script.Body)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID, accountId)
            .withContext(SpritesSaveAsFileHandler.CONTEXT_TITLE, 'Pipeline forecast')
            .withPolling(1, 30);
        return SpritesBackgroundOffloadJob.start(spec);
    }

    @TestVisible
    private static void checkWorkSize(Integer deals, Integer simulations) {
        if ((Long) deals * simulations > MAX_WORK) {
            throw new SpritesException(
                'Sprites: deals times simulations must be ' + MAX_WORK + ' or less. Use fewer simulations.'
            );
        }
    }

    @TestVisible
    private static String toCsv(List<Opportunity> pipeline) {
        List<String> lines = new List<String>{ 'name,stage,amount,probability,close_date' };
        for (Opportunity opp : pipeline) {
            lines.add(
                String.join(
                    new List<String>{
                        csvValue(opp.Name),
                        csvValue(opp.StageName),
                        opp.Amount == null ? '' : opp.Amount.setScale(2).toPlainString(),
                        opp.Probability == null ? '' : String.valueOf(opp.Probability.intValue()),
                        opp.CloseDate == null ? '' : String.valueOf(opp.CloseDate)
                    },
                    ','
                )
            );
        }
        return String.join(lines, '\n') + '\n';
    }

    private static String csvValue(String value) {
        if (value == null) {
            return '';
        }
        if (value.containsAny(',"\n\r')) {
            return '"' + value.replace('"', '""') + '"';
        }
        return value;
    }
}
