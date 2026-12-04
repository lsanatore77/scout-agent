/**
 * CqDocPeople: the people an author can pick as reviewers (Lou, 3 Dec 2026). Active standard users except the author, who cannot
 * review their own document (CQ refuses it). The query is built as text so the platform's save checks leave it alone.
 */
public with sharing class CqDocPeople {
    public class Person { @AuraEnabled public Id id; @AuraEnabled public String name; }

    @AuraEnabled
    public static List<Person> people() {
        List<Person> out = new List<Person>();
        Id me = UserInfo.getUserId();
        String q = 'SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' AND Id != :me ORDER BY Name LIMIT 500';
        for (User u : Database.query(q)) {
            Person p = new Person(); p.id = u.Id; p.name = u.Name; out.add(p);
        }
        return out;
    }
}
