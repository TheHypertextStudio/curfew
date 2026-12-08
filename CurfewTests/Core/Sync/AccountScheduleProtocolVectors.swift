import Foundation

/// Account schedule vectors copied verbatim from curfew-protocols v0.0.16
/// (`tests/vectors/v2-golden.json`): the `account-schedule-v1` and
/// `account-schedule-unknown-exception` cases, and the signed
/// `cryptography.accountScheduleRecord`. The package ships no resources, so
/// the JSON lives here, split only to fit the line limit.
enum AccountScheduleProtocolVectors {
    static let json = Data([
        #"{"accountScheduleUnknownException":{"days":{"friday":{"hoursLimitMinutes":720,"isDay"#,
        #"Off":false,"lockTime":"22:00","mode":"time","unlockTime":"05:00"},"monday":{"isDayOf"#,
        #"f":false,"lockTime":"22:00","mode":"time","unlockTime":"05:00"},"saturday":{"excepti"#,
        #"on":{"label":"Holiday"},"isDayOff":true,"lockTime":"22:00","mode":"time","unlockTime"#,
        #"":"05:00"},"sunday":{"isDayOff":false,"lockTime":"22:00","mode":"time","unlockTime":"#,
        #""05:00"},"thursday":{"isDayOff":false,"lockTime":"22:00","mode":"hours","unlockTime""#,
        #":"05:00"},"tuesday":{"hoursLimitMinutes":480,"isDayOff":false,"lockTime":"22:00","mo"#,
        #"de":"hours","unlockTime":"05:00"},"wednesday":{"hoursLimitMinutes":600,"isDayOff":fa"#,
        #"lse,"lockTime":"22:00","mode":"combined","unlockTime":"05:00"}},"schemaVersion":1},""#,
        #"accountScheduleV1":{"days":{"friday":{"hoursLimitMinutes":720,"isDayOff":false,"lock"#,
        #"Time":"22:00","mode":"time","unlockTime":"05:00"},"monday":{"isDayOff":false,"lockTi"#,
        #"me":"22:00","mode":"time","unlockTime":"05:00"},"saturday":{"exception":{},"isDayOff"#,
        #"":true,"lockTime":"22:00","mode":"time","unlockTime":"05:00"},"sunday":{"isDayOff":f"#,
        #"alse,"lockTime":"22:00","mode":"time","unlockTime":"05:00"},"thursday":{"isDayOff":f"#,
        #"alse,"lockTime":"22:00","mode":"hours","unlockTime":"05:00"},"tuesday":{"hoursLimitM"#,
        #"inutes":480,"isDayOff":false,"lockTime":"22:00","mode":"hours","unlockTime":"05:00"}"#,
        #","wednesday":{"hoursLimitMinutes":600,"isDayOff":false,"lockTime":"22:00","mode":"co"#,
        #"mbined","unlockTime":"05:00"}},"schemaVersion":1},"plaintextCanonical":"{\"days\":{\"#,
        #""friday\":{\"hoursLimitMinutes\":720,\"isDayOff\":false,\"lockTime\":\"22:00\",\"mod"#,
        #"e\":\"time\",\"unlockTime\":\"05:00\"},\"monday\":{\"isDayOff\":false,\"lockTime\":\"#,
        #""22:00\",\"mode\":\"time\",\"unlockTime\":\"05:00\"},\"saturday\":{\"exception\":{},"#,
        #"\"isDayOff\":true,\"lockTime\":\"22:00\",\"mode\":\"time\",\"unlockTime\":\"05:00\"}"#,
        #",\"sunday\":{\"isDayOff\":false,\"lockTime\":\"22:00\",\"mode\":\"time\",\"unlockTim"#,
        #"e\":\"05:00\"},\"thursday\":{\"isDayOff\":false,\"lockTime\":\"22:00\",\"mode\":\"ho"#,
        #"urs\",\"unlockTime\":\"05:00\"},\"tuesday\":{\"hoursLimitMinutes\":480,\"isDayOff\":"#,
        #"false,\"lockTime\":\"22:00\",\"mode\":\"hours\",\"unlockTime\":\"05:00\"},\"wednesda"#,
        #"y\":{\"hoursLimitMinutes\":600,\"isDayOff\":false,\"lockTime\":\"22:00\",\"mode\":\""#,
        #"combined\",\"unlockTime\":\"05:00\"}},\"schemaVersion\":1}","record":{"aadDigest":"T"#,
        #"1l_CkVGoYWg_wRfCABoxIApqridBZMH27kxSdj1puo","cipherSuite":"AES-256-GCM","ciphertext""#,
        #":"o1bmF3GMXado1OovG5rM-DVgENlQ3gxf5KnONv3_9xmQs2xRbDUvf1ZF_wOKBv19VGGhZnaXeiezfU6Luy"#,
        #"R0tD1qKhdl-vfSP002O6VabKu5Q61XX0sn4lUl-qT1xDkMuaDkOKuzolkE2hPZ6CiXeGOZJKT69c3_McZdrD"#,
        #"npIsF2uj0fSmPSoyT2-rcutb4xm8wQefQmsQ3doXJy8hgeFAxIbpqZHoXHZDFouo25gWI8Y0X95D3qgBOrML"#,
        #"UIV2Xzc1jkhdhCnYitrWFpcAKHs4PTgtJOYAaQS3dBgfz8hPZwc5BoZg1TiZKUXWlLUYR31AVnHWqm_DzNb2"#,
        #"1wLQjqaxjbBrtBv80N5DyF1iJu55nLjOJCrFMf9JRPTNMenk1opm6ARxu2N6vlUkUdUJcMbS2emWHGCd-b-T"#,
        #"93zDc07JUmIhFIeXbesBNwtk7bXgRfQLoK8_CfHjwKJJYsX-M_-EI1ilHec6NeewJX1QZo6gMMKUvA39cUn8"#,
        #"Pclgr43E_38gZ5h1yB1gwN_pmciEq3C04S8bR-_8xjYOMS9ZfnkT5kKOUxeG7WnY_mPM1LaoDqaa_9RvrBKY"#,
        #"Hpb1Km7ATcsJMnK3HpeyK2USbzNhhcbU8klldZLNE9-Jp20PNz6I7CgyM3fGhLsOy4cFui2BYms8X4gWpGWg"#,
        #"MCdPMpHhs45U_YDOYsTF2O_iI75DwOMArwrm5yNa-MC4LVd1wfPQlrKOnfZE44AWu5rNuf7ngWTdv7xHlpOo"#,
        #"MyRaj6QcpkLcZsH_W3ToFE1b2_AOjTi0kd5lK7xsxNvLlyf-_j8GqvTfdEBw-M5f2E9UcnSXs_bK_Ps6wAfJ"#,
        #"NJkFfosFqtXM4kJnm3XLM7b9BUwMQlQTPRyrtEGhy92_jxL4KNHVp5riPMKINgIenGiOLqApe2i86sBv3Dgo"#,
        #"SBgjoBFS18cACQJCjiNbTGES48ItY0QaRaMA","keyEpoch":1,"namespace":"account_settings","n"#,
        #"once":"oKGio6Slpqeoqaqr","recordId":"018f4f45-4d34-7d98-a6c5-4de1bd63a21c","signatur"#,
        #"e":"HyHYoc-ta97BlmOlksJreh1LLlbIpElJaKGDK2oa9FFpzeWcv7nkbiRxSuvpOseMkuceWZF2weFj7ir8"#,
        #"Qwr4kw","signatureAlgorithm":"ES256-P1363-SHA256","updatedAt":"2026-08-10T14:00:00.0"#,
        #"00Z","version":1,"writerCounter":1,"writerDeviceId":"018f4f45-a055-7502-8b0c-7276bfe"#,
        #"16c8f"},"rootKey":"ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8","signingPublicKeyJwk"#,
        #"":{"crv":"P-256","kty":"EC","x":"axfR8uEsQkf4vOblY6RA8ncDfYEt6zOg9KE5RdiYwpY","y":"T"#,
        #"-NC4v4af5uO5-tKfA-eFivOM1drMV7Oy7ZAaDe_UfU"}}"#
    ].joined().utf8)
}
