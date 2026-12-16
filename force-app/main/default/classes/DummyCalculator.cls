public with sharing class DummyCalculator {
    public static Integer add(Integer a, Integer b) {
        return nz(a) + nz(b);
    }

    public static Integer multiply(Integer a, Integer b) {
        return nz(a) * nz(b);
    }

    private static Integer nz(Integer value) {
        return value == null ? 0 : value;  
          
    }
}