public with sharing class DummyHelloService {
    public static String sayHello(String name) {
        String who = String.isBlank(name) ? 'World' : name;
        return 'Hello, ' + who + '!';
    }

    public static Integer addNumbers(Integer a, Integer b) {
        Integer x = a == null ? 0 : a;
        Integer y = b == null ? 0 : b;
        return x + y;
    }
}