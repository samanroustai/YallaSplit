import Foundation

/// Realistic Dubai restaurant bills for instant testing in Xcode Simulator and UI previews.
public enum SampleDubaiBills {

    public static let defaultEightFriends: [String] = [
        "Alexandre", "Sarah", "Karim", "Chloé",
        "Mehdi", "Camille", "Youssef", "Inès"
    ]

    /// Scenario 1: Table of 8 in Jumeirah with Pizza, Pastas, Shared Burrata, Shared Water (3 bottles),
    /// bottom-line 15% Careem DineOut discount, 7% Municipality Fee, 10% Service Charge, and 5% UAE VAT.
    public static func ilBorroJumeirahBill() -> BillReceipt {
        // Gross items:
        // 1. Burrata & Datterini (Shared starter): 115.00
        // 2. Calamari Fritti (Shared starter): 105.00
        // 3. Pizza Tartufo Nero: 165.00
        // 4. Pizza Margherita DOP: 95.00
        // 5. Tagliolini al Tartufo: 185.00
        // 6. Paccheri Lobster: 210.00
        // 7. Risotto Funghi Porcini: 150.00
        // 8. Branzino Grigliato: 195.00
        // 9. Lasagna Tradizionale: 135.00
        // 10. Filetto di Manzo: 245.00
        // 11. 3x Acqua Panna 750ml (Shared by water drinkers): 105.00 (3 * 35)
        // 12. 4x Virgin Mojito / Mocktails: 180.00 (4 * 45)
        // 13. 2x Tiramisu Classico (Shared dessert): 130.00 (2 * 65)
        // Gross sum = 2,015.00 AED (201500 fils)
        // Careem DineOut 15% Discount = -302.25 AED (30225 fils) -> Net = 1,712.75 AED (171275 fils)
        // 7% Municipality Fee on Net = 119.89 AED (11989 fils)
        // 10% Service Charge on Net = 171.28 AED (17128 fils)
        // 5% UAE VAT on (Net + Muni + Service = 2003.92) = 100.20 AED (10020 fils)
        // Printed Grand Total = 1712.75 + 119.89 + 171.28 + 100.20 = 2,104.12 AED (210412 fils)
        let items: [BillItem] = [
            BillItem(name: "Burrata & Datterini", quantity: 1, lineTotalFils: 11_500, category: .food),
            BillItem(name: "Calamari Fritti", quantity: 1, lineTotalFils: 10_500, category: .food),
            BillItem(name: "Pizza Tartufo Nero", quantity: 1, lineTotalFils: 16_500, category: .food),
            BillItem(name: "Pizza Margherita DOP", quantity: 1, lineTotalFils: 9_500, category: .food),
            BillItem(name: "Tagliolini al Tartufo", quantity: 1, lineTotalFils: 18_500, category: .food),
            BillItem(name: "Paccheri au Homard", quantity: 1, lineTotalFils: 21_000, category: .food),
            BillItem(name: "Risotto Funghi Porcini", quantity: 1, lineTotalFils: 15_000, category: .food),
            BillItem(name: "Branzino Grillé", quantity: 1, lineTotalFils: 19_500, category: .food),
            BillItem(name: "Lasagna Tradizionale", quantity: 1, lineTotalFils: 13_500, category: .food),
            BillItem(name: "Filetto di Manzo", quantity: 1, lineTotalFils: 24_500, category: .food),
            BillItem(name: "Acqua Panna 750ml", quantity: 3, lineTotalFils: 10_500, category: .drink),
            BillItem(name: "Mocktail Passione", quantity: 4, lineTotalFils: 18_000, category: .drink),
            BillItem(name: "Tiramisu Classico", quantity: 2, lineTotalFils: 13_000, category: .dessert)
        ]

        let discounts: [BillDiscount] = [
            BillDiscount(label: "Careem DineOut (-15%)", value: .fixed(fils: 30_225))
        ]

        let charges: [BillCharge] = [
            BillCharge(kind: .municipalityFee, label: "Municipality Fee (7%)", value: .fixed(fils: 11_989), isInclusive: false),
            BillCharge(kind: .serviceCharge, label: "Service Charge (10%)", value: .fixed(fils: 17_128), isInclusive: false),
            BillCharge(kind: .vat, label: "UAE VAT (5%)", value: .fixed(fils: 10_020), isInclusive: false)
        ]

        return BillReceipt(
            restaurantName: "Il Borro Tuscan Bistro — Jumeirah",
            currency: "AED",
            items: items,
            discounts: discounts,
            charges: charges,
            printedGrandTotalFils: 210_412
        )
    }

    /// Scenario 2: Zuma DIFC with Entertainer 2-for-1 fixed discount (-210 AED), Service Charge 10%, DIFC Fee & 5% VAT.
    public static func zumaDIFCBill() -> BillReceipt {
        // Gross sum = 160 + 95 + 210 + 210 + 185 + 120 + 70 = 1,050.00 AED (105000 fils)
        // Entertainer Main Course = -210.00 AED -> Net = 840.00 AED (84000 fils)
        // 10% Service Charge = 84.00 AED (8400 fils)
        // 5% UAE VAT on (840 + 84 = 924) = 46.20 AED (4620 fils)
        // Printed Grand Total = 840 + 84 + 46.20 = 970.20 AED (97020 fils)
        let items: [BillItem] = [
            BillItem(name: "Spicy Edamame (À partager)", quantity: 1, lineTotalFils: 16_000, category: .food),
            BillItem(name: "Crispy Fried Squid", quantity: 1, lineTotalFils: 9_500, category: .food),
            BillItem(name: "Miso Black Cod", quantity: 1, lineTotalFils: 21_000, category: .food),
            BillItem(name: "Ribeye Wagyu Tataki", quantity: 1, lineTotalFils: 21_000, category: .food),
            BillItem(name: "Salmon Teriyaki", quantity: 1, lineTotalFils: 18_500, category: .food),
            BillItem(name: "Yuzu Virgin Spritz", quantity: 3, lineTotalFils: 12_000, category: .drink),
            BillItem(name: "San Pellegrino 750ml", quantity: 2, lineTotalFils: 7_000, category: .drink)
        ]

        return BillReceipt(
            restaurantName: "Zuma — DIFC Dubai",
            currency: "AED",
            items: items,
            discounts: [
                BillDiscount(label: "The Entertainer (1 Plat Offert)", value: .fixed(fils: 21_000))
            ],
            charges: [
                BillCharge(kind: .serviceCharge, label: "Service Charge (10%)", value: .fixed(fils: 8_400), isInclusive: false),
                BillCharge(kind: .vat, label: "UAE VAT (5%)", value: .fixed(fils: 4_620), isInclusive: false)
            ],
            printedGrandTotalFils: 97_020
        )
    }

    /// Scenario 3: Dubai Marina casual bistro where menu prices ALREADY include 5% VAT (VAT Inclusive receipt) + flat Fazaa 100 AED discount.
    public static func marinaVATInclusiveBill() -> BillReceipt {
        // Gross sum = 85 + 90 + 110 + 75 + 60 + 80 = 500.00 AED
        // Fazaa Discount = -100.00 AED -> Net & Grand Total = 400.00 AED
        // VAT 5% Included = 400 * 5 / 105 = 19.05 AED (isInclusive: true -> NOT added twice!)
        let items: [BillItem] = [
            BillItem(name: "Hummus Truffe & Pain Pita", quantity: 1, lineTotalFils: 8_500, category: .food),
            BillItem(name: "Pizza Burrata", quantity: 1, lineTotalFils: 9_000, category: .food),
            BillItem(name: "Penne Arrabbiata", quantity: 1, lineTotalFils: 11_000, category: .food),
            BillItem(name: "Salade César Poulet", quantity: 1, lineTotalFils: 7_500, category: .food),
            BillItem(name: "Grande Eau Plate (x2)", quantity: 2, lineTotalFils: 6_000, category: .drink),
            BillItem(name: "Chicha Menthe Citron", quantity: 1, lineTotalFils: 8_000, category: .shisha)
        ]

        return BillReceipt(
            restaurantName: "Marina Social Lounge — Dubai Marina",
            currency: "AED",
            items: items,
            discounts: [
                BillDiscount(label: "Remise Carte Fazaa", value: .fixed(fils: 10_000))
            ],
            charges: [
                BillCharge(kind: .vat, label: "TVA 5% (Incluse dans les prix)", value: .fixed(fils: 1_905), isInclusive: true)
            ],
            printedGrandTotalFils: 40_000
        )
    }
}
