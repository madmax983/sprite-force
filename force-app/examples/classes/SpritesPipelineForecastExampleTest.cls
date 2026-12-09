@IsTest
private class SpritesPipelineForecastExampleTest {
    private static Account accountWithPipeline() {
        Account a = new Account(Name = 'Acme');
        insert a;
        insert new List<Opportunity>{
            new Opportunity(
                AccountId = a.Id,
                Name = 'Big, "Deal"',
                StageName = 'Prospecting',
                CloseDate = Date.newInstance(2027, 1, 31),
                Amount = 1000,
                Probability = 10
            ),
            new Opportunity(
                AccountId = a.Id,
                Name = 'Renewal',
                StageName = 'Negotiation/Review',
                CloseDate = Date.newInstance(2027, 2, 28),
                Amount = 250.5,
                Probability = 90
            ),
            new Opportunity(
                AccountId = a.Id,
                Name = 'Lost one',
                StageName = 'Closed Lost',
                CloseDate = Date.newInstance(2026, 6, 30),
                Amount = 99
            )
        };
        return a;
    }

    @IsTest
    static void runUploadsCsvAndScriptAndStartsBackgroundJob() {
        Account a = accountWithPipeline();
        SpritesBackgroundOffloadJob.chainedForTest = new List<SpritesBackgroundOffloadJob>();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(404, '{"error":"sprite not found"}')
            .enqueue(201, '{"id":"spr_1","name":"x"}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"type":"started","timestamp":1}\n', 'application/x-ndjson');
        Test.startTest();
        Id jobId = SpritesPipelineForecastExample.run(a.Id, 5000);
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual(6, mock.requests.size());
        String csv;
        String script;
        for (HttpRequest req : mock.requests) {
            if (req.getEndpoint().contains('%2Fopportunities.csv')) {
                csv = req.getBodyAsBlob().toString();
            }
            if (req.getEndpoint().contains('%2Fforecast.py')) {
                script = req.getBodyAsBlob().toString();
            }
        }
        Assert.isTrue(csv.startsWith('name,stage,amount,probability,close_date\n'), csv);
        Assert.isTrue(csv.contains('"Big, ""Deal""",Prospecting,1000.00,10,2027-01-31\n'), csv);
        Assert.isTrue(csv.contains('Renewal,Negotiation/Review,250.50,90,2027-02-28\n'), csv);
        Assert.isFalse(csv.contains('Lost one'), csv);
        Assert.isTrue(script.contains('def main'), script);

        Map<String, Object> started = (Map<String, Object>) JSON.deserializeUntyped(mock.lastRequest().getBody());
        List<Object> args = (List<Object>) started.get('args');
        Assert.areEqual(
            new List<Object>{ 'python3', 'forecast.py', 'opportunities.csv', 'forecast.json', '5000' },
            new List<Object>{ args[1], args[2], args[3], args[4], args[5] }
        );
        Assert.areEqual(1, SpritesBackgroundOffloadJob.chainedForTest.size());
        SpritesOffloadSpec spec = SpritesBackgroundOffloadJob.chainedForTest[0].spec;
        Assert.areEqual(String.valueOf(a.Id), spec.context.get(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID));
        Assert.isTrue(spec.jobId.startsWith('forecast-'), spec.jobId);
    }

    @IsTest
    static void noOpenPipelineThrows() {
        Account a = new Account(Name = 'Empty');
        insert a;
        try {
            SpritesPipelineForecastExample.run(a.Id, 1000);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('no open opportunities'), e.getMessage());
        }
    }

    @IsTest
    static void simulationCountIsChecked() {
        for (Integer bad : new List<Integer>{ null, 0, 1000001 }) {
            try {
                SpritesPipelineForecastExample.run(null, bad);
                Assert.fail('Expected SpritesException for ' + bad);
            } catch (SpritesException e) {
                Assert.isTrue(e.getMessage().contains('simulations'), e.getMessage());
            }
        }
    }

    @IsTest
    static void workSizeIsLimited() {
        SpritesPipelineForecastExample.checkWorkSize(500, 1000000);
        try {
            SpritesPipelineForecastExample.checkWorkSize(501, 1000000);
            Assert.fail('Expected SpritesException');
        } catch (SpritesException e) {
            Assert.isTrue(e.getMessage().contains('simulations'), e.getMessage());
        }
    }

    @IsTest
    static void installWorkerInstallsTheForecastTask() {
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"id":"spr_1","name":"worker-1"}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"type":"started","timestamp":1}\n', 'application/x-ndjson');
        Test.startTest();
        String outcome = SpritesPipelineForecastExample.installWorker('worker-1');
        Test.stopTest();

        Assert.areEqual(SpritesWorker.INSTALL_STARTED, outcome);
        HttpRequest task = mock.requests[2];
        Assert.isTrue(task.getEndpoint().contains('%2Ftasks%2Fforecast.py'), task.getEndpoint());
        Assert.isTrue(task.getBodyAsBlob().toString().contains('def main'));
    }

    @IsTest
    static void runOnWorkerSendsOnlyTheCsvAndStartsAWorkerJob() {
        Account a = accountWithPipeline();
        SpritesWorkerJob.chainedForTest = new List<SpritesWorkerJob>();
        SpritesHttpMock mock = SpritesHttpMock.install()
            .enqueue(200, '{"name":"salesforce-worker","cmd":"python3","state":{"status":"running"}}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(404, '{"error":"not found"}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"path":"/x","size":1}')
            .enqueue(200, '{"source":"/a","dest":"/b"}');
        Test.startTest();
        Id jobId = SpritesPipelineForecastExample.runOnWorker(a.Id, 5000, 'worker-1');
        Test.stopTest();

        Assert.isNotNull(jobId);
        Assert.areEqual(6, mock.requests.size());
        Assert.isTrue(mock.requests[3].getEndpoint().contains('%2Fopportunities.csv'), mock.requests[3].getEndpoint());
        Map<String, Object> manifest = (Map<String, Object>) JSON.deserializeUntyped(
            mock.requests[4].getBodyAsBlob().toString()
        );
        Assert.areEqual('forecast.py', manifest.get('task'));
        Assert.areEqual(
            new List<Object>{ 'opportunities.csv', 'forecast.json', '5000' },
            (List<Object>) manifest.get('args')
        );
        SpritesOffloadSpec chained = SpritesWorkerJob.chainedForTest[0].spec;
        Assert.areEqual('worker-1', chained.getSpriteName());
        Assert.isFalse(chained.deleteSprite);
        Assert.areEqual(String.valueOf(a.Id), chained.context.get(SpritesSaveAsFileHandler.CONTEXT_RECORD_ID));
    }
}
