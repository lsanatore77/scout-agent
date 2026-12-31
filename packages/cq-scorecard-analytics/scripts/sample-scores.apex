// Sample scores for the install test (never for a customer's org): 3 sites, 6 measures, 2025 history and 2026 scored.
// Runs outside the package, so every name carries the package's prefix. Does nothing when the org already has sites.
if ([SELECT COUNT() FROM enablement__Quality_Site__c] == 0) {
    List<enablement__Quality_Site__c> sites = new List<enablement__Quality_Site__c>{
        new enablement__Quality_Site__c(Name = 'Sample Site Chicago', enablement__Active__c = true, enablement__GPS__Latitude__s = 41.88, enablement__GPS__Longitude__s = -87.63),
        new enablement__Quality_Site__c(Name = 'Sample Site Dallas', enablement__Active__c = true, enablement__GPS__Latitude__s = 32.78, enablement__GPS__Longitude__s = -96.80),
        new enablement__Quality_Site__c(Name = 'Sample Site Denver', enablement__Active__c = true, enablement__GPS__Latitude__s = 39.74, enablement__GPS__Longitude__s = -104.99)
    };
    insert sites;
    // key, name, area, kind, unit, monthly target
    List<List<String>> defs = new List<List<String>>{
        new List<String>{ 'Complaint_Count', '# of Complaints', 'Complaint Management', 'Count', 'complaints', '10' },
        new List<String>{ 'Complaint_Cycle_Time', 'Cycle Time', 'Complaint Management', 'Average Time', 'days', '30' },
        new List<String>{ 'NC_Count', '# of NCs', 'Nonconformance', 'Count', 'NCs', '8' },
        new List<String>{ 'NC_Cycle_Time', 'NC Cycle Time', 'Nonconformance', 'Average Time', 'days', '20' },
        new List<String>{ 'Audit_Finding_Count', '# of Audit Findings', 'Audits', 'Count', 'findings', '6' },
        new List<String>{ 'Audit_Finding_Closure_Time', 'Finding Closure Time', 'Audits', 'Average Time', 'days', '25' }
    };
    List<enablement__Quality_Measure__c> ms = new List<enablement__Quality_Measure__c>();
    Integer n = 0;
    for (List<String> d : defs) {
        n++;
        ms.add(new enablement__Quality_Measure__c(Name = d[1], enablement__Measure_Key__c = d[0], enablement__Solution__c = d[2], enablement__Kind__c = d[3],
            enablement__Unit__c = d[4], enablement__Direction__c = 'Higher is worse', enablement__Order__c = n, enablement__Active__c = true, enablement__Weight__c = 50));
    }
    insert ms;
    List<enablement__Measure_Target__c> ts = new List<enablement__Measure_Target__c>();
    List<String> course = new List<String>{ 'On track', 'At risk', 'Off track' };
    for (Integer s = 0; s < sites.size(); s++) {
        for (Integer m = 0; m < ms.size(); m++) {
            Decimal target = Decimal.valueOf(defs[m][5]);
            ts.add(new enablement__Measure_Target__c(enablement__Measure__c = ms[m].Id, enablement__Quality_Site__c = sites[s].Id, enablement__Year__c = 2026,
                enablement__Target__c = target, enablement__Average__c = target, enablement__SD__c = target / 5, enablement__Band1__c = target * 1.2,
                enablement__Band2__c = target * 1.4, enablement__Band3__c = target * 1.6, enablement__Status__c = 'Active', enablement__Source__c = 'Imported history',
                enablement__Target_Method__c = 'Automatic', enablement__Course_Status__c = course[s],
                enablement__Unique_Key__c = defs[m][0] + '|' + sites[s].Id + '|2026'));
        }
    }
    insert ts;
    List<Decimal> level = new List<Decimal>{ 0.85, 1.05, 1.35 };                      // a good, a middling and a poor site
    List<Decimal> wave = new List<Decimal>{ 0, 0.1, -0.1, 0.2, -0.2, 0.05, -0.05, 0.15, -0.15, 0.1, 0, -0.1 };
    List<enablement__Measure_Result__c> rs = new List<enablement__Measure_Result__c>();
    List<Decimal> got = new List<Decimal>{ 0, 0, 0 };
    Integer t = 0;
    for (Integer s = 0; s < sites.size(); s++) {
        for (Integer m = 0; m < ms.size(); m++) {
            Decimal target = Decimal.valueOf(defs[m][5]);
            for (Integer mo = 1; mo <= 12; mo++) {
                Date d25 = Date.newInstance(2025, mo, 1), d26 = Date.newInstance(2026, mo, 1);
                Decimal w = wave[Math.mod(mo - 1 + m, 12)];
                String key = defs[m][0] + '|' + sites[s].Id + '|';
                String mm = String.valueOf(mo).leftPad(2, '0');
                rs.add(new enablement__Measure_Result__c(enablement__Measure__c = ms[m].Id, enablement__Quality_Site__c = sites[s].Id, enablement__Period_Start__c = d25,
                    enablement__Value__c = (target * (1 + w)).setScale(1), enablement__Items__c = 1, enablement__Source__c = 'Imported', enablement__Weight__c = 50,
                    enablement__Unique_Key__c = key + '2025-' + mm));
                Decimal v = (target * (level[s] + w)).setScale(1);
                Decimal over = v / target;
                Decimal share = over <= 1 ? 0 : (over <= 1.2 ? 5 : (over <= 1.4 ? 20 : (over <= 1.6 ? 60 : 100)));
                Decimal score = 50 - 50 * share / 100;
                got[s] += score;
                rs.add(new enablement__Measure_Result__c(enablement__Measure__c = ms[m].Id, enablement__Quality_Site__c = sites[s].Id, enablement__Measure_Target__c = ts[t].Id,
                    enablement__Period_Start__c = d26, enablement__Value__c = v, enablement__Items__c = 1, enablement__Source__c = 'Imported', enablement__Weight__c = 50,
                    enablement__Score__c = score, enablement__Share__c = share, enablement__Deduction__c = 50 - score,
                    enablement__Band__c = share == 0 ? 'On target' : (share == 5 ? '1 SD' : (share == 20 ? '2 SD' : (share == 60 ? '3 SD' : 'Beyond 3 SD'))),
                    enablement__Color__c = share <= 5 ? 'Green' : (share == 20 ? 'Yellow' : 'Red'), enablement__Month_Target__c = target,
                    enablement__Target_To_Date__c = defs[m][3] == 'Count' ? target * mo : target, enablement__Scored_On__c = Datetime.now(),
                    enablement__Unique_Key__c = key + '2026-' + mm));
            }
            t++;
        }
    }
    insert rs;
    for (Integer s = 0; s < sites.size(); s++) {
        sites[s].enablement__Score__c = (got[s] / 36).setScale(0);                     // 72 rows worth 50 points each, as a percentage
        sites[s].enablement__Score_Year__c = 2026;
    }
    update sites;
    System.debug('Sample scores made: ' + rs.size());
}
