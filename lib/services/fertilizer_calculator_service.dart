import '../models/fertilizer_calculation.dart';

class FertilizerCalculatorService {
  static FertilizerCalculation calculate({
    required double area,
    required double yieldPerHectare,
    required double ratePerHectare,
    required double pricePerBag,
    required double seedCost,
    required double otherCost,
    required double? budget,
  }) {
    final quantityKg = area * ratePerHectare;
    final bags = (quantityKg / 50).ceil();
    final fertilizerCost = bags * pricePerBag;
    return FertilizerCalculation(
      area: area,
      yieldPerHectare: yieldPerHectare,
      quantityKg: quantityKg,
      bags: bags,
      fertilizerCost: fertilizerCost,
      seedCost: seedCost,
      otherCost: otherCost,
      totalInputCost: fertilizerCost + seedCost + otherCost,
      budget: budget,
    );
  }

  static List<ComparisonEstimate> compare({
    required List<FertilizerOption> fertilizers,
    required double area,
    required String selectedFertilizer,
    required double selectedRatePerHectare,
    required double selectedPricePerBag,
  }) {
    final estimates = fertilizers.map((option) {
      final selected = option.name == selectedFertilizer;
      final rate = selected ? selectedRatePerHectare : option.ratePerHectare;
      final price = selected ? selectedPricePerBag : option.pricePerBag;
      final quantity = area * rate;
      final bags = (quantity / 50).ceil();
      return ComparisonEstimate(
        name: option.name,
        quantityKg: quantity,
        bags: bags,
        cost: bags * price,
        isSelected: selected,
      );
    }).toList();

    if (!fertilizers.any((option) => option.name == selectedFertilizer)) {
      final quantity = area * selectedRatePerHectare;
      final bags = (quantity / 50).ceil();
      estimates.add(
        ComparisonEstimate(
          name: selectedFertilizer,
          quantityKg: quantity,
          bags: bags,
          cost: bags * selectedPricePerBag,
          isSelected: true,
        ),
      );
    }

    return estimates;
  }
}
