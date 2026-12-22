/**
 * CqMeasureJob: runs the Site Scorecard once a month (Lou, 21 Dec 2026). Scores last month, and in January also sets
 * the new year's targets. Start it once with CqMeasureJob.scheduleMonthly() (2nd of each month, 3 AM).
 */
public with sharing class CqMeasureJob implements Schedulable {
    public static final String JOB_NAME = 'CQ.AI Site Scorecard';

    public void execute(SchedulableContext ctx) { runFor(Date.today()); }

    public static void runFor(Date today) {
        Date lastMonth = today.toStartOfMonth().addMonths(-1);
        CqMeasureEngine.run(lastMonth.year(), lastMonth);
        if (today.month() == 1) { CqMeasureEngine.run(today.year(), today.toStartOfMonth().addMonths(-1)); }   // the new year's targets
    }

    public static String scheduleMonthly() {
        return System.schedule(JOB_NAME, '0 0 3 2 * ?', new CqMeasureJob());
    }
}
