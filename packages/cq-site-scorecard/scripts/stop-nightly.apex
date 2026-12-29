// Pauses the nightly scoring: Salesforce can refuse to update a class while a job that uses it is scheduled.
for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = 'CQ.AI Site Scorecard']) { System.abortJob(c.Id); }
